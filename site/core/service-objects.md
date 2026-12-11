# Service Objects

Every Servus service lives in its own namespaced module with a `Service` class at the root. The module boundary makes the public surface explicit — outside callers only touch `Service.call`. Everything else is internal to the action.

## Arguments

A service declares its arguments in its `arguments` schema, and nowhere else. It does not write `initialize`:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  schema arguments: {
    type: "object",
    required: ["from_account", "to_account", "gold_dragons"],
    properties: {
      from_account: { type: "object" },
      to_account: { type: "object" },
      gold_dragons: { type: "integer", minimum: 1 },
      memo: { type: "string", default: "" }
    }
  }

  def call
    decline(:"treasury.same_account") if from_account == to_account

    from_account.withdraw!(gold_dragons)
    to_account.deposit!(gold_dragons)

    complete(transferred: gold_dragons, memo: memo)
  end
end
```

Servus gives every service the same `initialize`. When the service is called, Servus checks the arguments against the [schema](/features/schema-validation), then builds the service. For each property in the schema's top-level `properties`, it:

- sets an instance variable of the same name (`@gold_dragons`) to the value passed, else to the property's `default`, else to `nil`
- defines a private reader of the same name (`gold_dragons`)

Use the reader rather than the instance variable. Readers are private, so callers still only touch `Service.call`.

The rules:

- **Arguments come only from the schema.** An argument the schema does not list raises `ArgumentError` (`unknown keyword: :x`), as an unknown keyword does for any Ruby method. A schema with `additionalProperties: false` refuses it first, with `Servus::InvalidArgumentsError`.
- **Only top-level `properties`.** Properties inside `allOf` are not arguments: a call passing one passes validation, then raises `ArgumentError` (`unknown keyword: :x`).
- **No schema, no arguments.** A service without an `arguments` schema takes none: `Service.call` with any argument raises `ArgumentError`.
- **Static defaults go in the schema.** `memo: { type: "string", default: "" }` gives `memo` the value `""` when it is not passed. Each call gets its own copy, so a default `[]` or `{}` is never shared. A Hash default arrives with Symbol keys, as a caller would pass it: `default: { "march_to" => "the Wall" }` gives `{ march_to: "the Wall" }`.
- **Computed defaults go in `call`.** A schema default is a fixed value, so a default such as `Time.current` belongs in `call` or a private method: `at || Time.current`.
- **No `initialize`.** A service that writes its own `initialize`, or gets one from a module such as [Dry::Initializer](https://dry-rb.org/gems/dry-initializer/), raises `Servus::InitializerDefinedError` the first time it is called. Move what it takes into the schema.
- **Property names are Ruby names.** A property must be a valid Ruby method name (snake_case letters, digits and underscores), and must not replace a public method every object has, such as `hash`, `class`, `send`, `method` or `display`, or a method Servus gives every service, such as `complete`, `decline` or `logger`. Either raises `ArgumentError` the first time the service is called. Rename the argument.
- **Your own methods win.** If the service already has a method named like an argument (its own, or a `lazily` resolver), Servus keeps it and defines no reader for that argument.
- **Subclasses.** A subclass without its own `arguments` schema takes its parent's arguments. A subclass that declares one replaces the parent's, so it lists every argument it takes, the parent's included.
- **`lazily` still works.** A [lazy resolver](/features/lazy-resolvers) reads the same instance variable, so `lazily :from_account, finds: Account` makes the `from_account` reader return the record. The argument still needs its property in the schema.

## Directory structure

Each service owns its namespace directory. Service-specific helpers live under `support/` and should never be used outside the service.

```text
app/services/
├── treasury/
│   └── transfer_gold/
│       ├── service.rb
│       └── support/
│           ├── balance_snapshot.rb
│           └── ledger_formatter.rb
└── ravens/
    └── dispatch_message/
        ├── service.rb
        └── support/
            └── payload_builder.rb
```
## Why the namespace matters

**Encapsulation.** The only public interface is `Service.call`. Support classes, private methods, and internal state stay behind the module boundary.

**Naming freedom.** Two services can both have a `Support::Client` or `Support::Validator` without colliding. Simple names stay simple.

**Refactorability.** If nothing inside the namespace leaks, you can rename, move, or delete the entire directory with confidence that nothing else breaks.
## Why support classes should never leak

Support classes are written for their parent service's context. Using them elsewhere creates silent coupling — changes to the support class gain an invisible blast radius across unrelated services.

If multiple services need the same capability, that's usually a sign that a service is missing. Extract the shared work into its own service first — then a concern or `lib/` class if a service doesn't fit.

## Composition

Services can call other services. The safest default is to return a declined downstream response unchanged unless the calling service has a reason to translate it.

```ruby
def call
  reserve = Treasury::ReserveFunds::Service.call(account: account, amount: amount)
  return reserve unless reserve.completed?

  dispatch = Ravens::DispatchReceipt::Service.call(transfer_id: reserve.data.transfer_id)
  return dispatch unless dispatch.completed?

  complete(transfer: reserve.data, receipt: dispatch.data)
end
```

## When to extract a service

Extraction pays off when an action has a business name, more than one meaningful way to decline, or enough orchestration that a dedicated boundary helps the reader. If the code is simply formatting data or mapping one record, a plain Ruby class is simpler.
