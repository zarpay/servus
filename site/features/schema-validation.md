# Schema Validation

Servus can validate a service's arguments before execution and its result after execution using [JSON Schema](https://json-schema.org/understanding-json-schema). The arguments schema is also where a service declares what it takes: each of its properties becomes an argument and a private reader (see [Arguments](/core/service-objects#arguments)), and a service without one takes no arguments. The other schemas are opt-in. Servus validates with the [`json_schemer`](https://github.com/davishmcclurg/json_schemer) gem, reading schemas as draft-07.

## Defining schemas

Schemas are declared inline with the `schema` DSL, in the service class itself:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  schema(
    arguments: {
      type: "object",
      required: ["from_account", "to_account", "gold_dragons"],
      properties: {
        from_account: { type: ["integer", "object"] },
        to_account: { type: ["integer", "object"] },
        gold_dragons: { type: "integer", minimum: 1 }
      }
    },
    result: {
      type: "object",
      required: ["transferred", "from_balance", "to_balance"],
      properties: {
        transferred: { type: "number" },
        from_balance: { type: "number" },
        to_balance: { type: "number" }
      }
    }
  )
end
```

You can define just one if you only need argument or result validation:

```ruby
schema result: {
  type: "object",
  required: ["transferred"],
  properties: {
    transferred: { type: "number" }
  }
}
```

Calling `schema` again only touches the keys you pass, so you can declare each
one separately. Passing a key explicitly as `nil` raises — an explicit `nil` is
almost always a lookup that failed, and accepting it would leave the service
silently unvalidated.

Events declare a payload schema the same way:

```ruby
class GoldTransferredEvent < Servus::Event
  schema payload: {
    type: "object",
    required: ["from_account", "gold_dragons"]
  }
end
```

Subclasses inherit their parent's schemas, and can override any of them
without affecting the parent. A subclass's `arguments` schema replaces its
parent's whole, so it lists every argument the subclass takes.

Read a class's compiled schema, with every `$ref` resolved, with `schema_for`:

```ruby
Treasury::TransferGold::Service.schema_for(:arguments)  # also :result, :decline, :stream
GoldTransferred.schema_for(:payload)
```

It returns `nil` when the class declares no schema of that type.

## Sharing schemas between services

Declaring schemas inline keeps a service's contract in the file that implements
it. To avoid re-typing the same shapes across services, register the shared
parts once and reference them with `$ref` — see [Shared Schemas](/features/shared-schemas).

```ruby
schema arguments: {
  type: "object",
  properties: {
    gold_dragons: { "$ref" => "#/core/$defs/amount" }
  }
}
```

## What schemas buy you

### In production code

Argument validation runs before your `call` method. This means you can trust the types and shape of your inputs inside `call` — no defensive type checks, no nil guards on required fields, no "is this actually an integer?" conditionals. The schema already rejected bad input.

```ruby
# Without schemas — defensive code creeps in
def call
  decline(:"treasury.invalid_amount", message: "amount required") unless gold_dragons
  decline(:"treasury.invalid_amount", message: "amount must be integer") unless gold_dragons.is_a?(Integer)
  decline(:"treasury.invalid_amount", message: "amount must be positive") unless gold_dragons > 0

  # finally, the actual business logic...
end

# With schemas — call only contains business logic
def call
  SufficientBalanceGuard.enforce!(account: from_account, amount: gold_dragons)

  from_account.withdraw!(gold_dragons)
  to_account.deposit!(gold_dragons)

  complete(
    transferred: gold_dragons,
    from_balance: from_account.balance,
    to_balance: to_account.balance
  )
end
```

Result validation runs after `call` returns. This catches bugs where the service returns data that doesn't match its contract — not just in tests, but in production. If someone changes the `call` method and forgets to return a required field, the schema catches it immediately.

### In test suites

With schemas in place, there's no need to write tests that verify a service rejects bad types or missing fields — the schema *is* the test. That entire category of specs disappears.

Adding `description` values to your schema properties also makes the schema a useful source of documentation for the people and agents calling the service.

## Decline schemas

A decline schema describes the reason a service declines with: its `code`, `kind` and `data`, checked as `{ code:, kind:, data: }`. The message is left out: it is prose for people, and resolving it can need the data being checked. Every decline of the service is checked against it, also one with no `data:`. Its main use is to list the codes the service can decline with:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  schema(
    decline: {
      type: "object",
      properties: {
        code: { enum: ["treasury.same_account", "treasury.insufficient_funds", "treasury.ledger_unavailable"] }
      }
    }
  )
end
```

A decline with any other code raises `Servus::InvalidResultError`, as a result that breaks its schema does:

```ruby
decline(:"treasury.account_not_found")
# => raises Servus::InvalidResultError:
#    Invalid decline treasury.account_not_found from Treasury::TransferGold::Service:
#    value at `/code` is not one of: ["treasury.same_account", "treasury.insufficient_funds", "treasury.ledger_unavailable"]
```

That covers every way the service declines: `decline`, a [guard's](/features/guards) `enforce!`, a [`rescue_from`](/features/error-handling#rescue-from-—-declarative-exception-handling), and a decline that ends a [stream](/features/streaming). `error!` is not checked: it raises `Servus::Error` rather than returning a response. So the enum is a list a client can rely on, and the schema says it in one place for the people and agents calling the service.

The reason is checked as JSON, so the codes in the enum are strings.

### Rules for the data

The shape of one code's data belongs in its [catalog entry](/features/code-catalog#data-schema), which every service declining with the code is checked against. A service's own rules for the data go under `properties.data`. They apply to every decline of the service, and `data` is `null` for a decline without data, so allow `null` when some of its declines carry none:

```ruby
schema(
  decline: {
    type: "object",
    properties: {
      code: { enum: ["payments.card.refused", "payments.card.expired"] },
      data: {
        type: ["object", "null"],
        properties: {
          reason: { type: "string" },
          decline_code: { type: "string" }
        }
      }
    }
  }
)
```

A rule for one code's data only, in the service's schema, is written with `if` and `then`:

```ruby
schema(
  decline: {
    type: "object",
    properties: {
      code: { enum: ["payments.card.refused", "payments.card.expired"] }
    },
    if: { properties: { code: { const: "payments.card.refused" } } },
    then: { properties: { data: { type: "object", required: ["decline_code"] } } }
  }
)
```

The service's decline schema is skipped when it is not defined. The catalog entry's `data` schema and the service's decline schema are both checked.

## What happens on validation failure

Invalid arguments raise `Servus::InvalidArgumentsError` before the service is instantiated. Invalid results raise `Servus::InvalidResultError` after `call` returns. Both are subclasses of `Servus::ValidationError`.

```ruby
Treasury::TransferGold::Service.call(from_account: 1, to_account: 2, gold_dragons: "fifty")
# => raises Servus::InvalidArgumentsError: Invalid arguments for Treasury::TransferGold::Service: value at `/gold_dragons` is not an integer
```

Both are programming errors, not declines. The goal is never to catch or rescue a `ValidationError` — it's a signal that something upstream of the service is passing bad data, or the service itself is returning the wrong shape. An argument validation error means the caller has a bug. A result validation error means the service has a bug. Either way, the fix is in the code, not in error handling.

## How schemas are read

Schemas are validated with the [`json_schemer`](https://github.com/davishmcclurg/json_schemer) gem, which Servus depends on. A `pattern` is read as an ECMAScript regex, as JSON Schema defines it, so `^...$` covers the whole value:

```ruby
schema arguments: { type: "object", properties: { code: { type: "string", pattern: "^[0-9]+$" } } }

MyService.call(code: "123\nDROP")
# => raises Servus::InvalidArgumentsError: Invalid arguments for MyService: string at `/code` does not match pattern: ^[0-9]+$
```

Schemas are read as draft-07, and the `date-time`, `ipv4`, `ipv6` and `uri` formats are checked. A `uri` may be relative: only a value that does not parse is refused. Other formats, such as `email` and `date`, are accepted without a check, and `contentEncoding` and `contentMediaType` are annotations only.

A pattern must be valid ECMAScript. Ruby-only syntax such as `\A`, `\z` or `\h` raises `JSONSchemer::InvalidEcmaRegexp` when the schema is used; write `^`, `$` and `[0-9a-fA-F]`.

## Enforcing schema usage

A service that takes arguments always has an arguments schema, since that is where its arguments are declared. Result and payload schemas are optional by default. If your team wants to require them across all services and events, enable the enforcement config flags:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.require_service_result_schema = true
  config.require_event_payload_schema  = true
end
```

When enabled, a service or event without the corresponding schema raises `SchemaRequiredError`. The result schema is only enforced on completed responses — decline schemas remain optional.

### CI enforcement with `have_schema`

For teams that want to enforce schemas in CI without enabling runtime checks, use the `have_schema` matcher:

```ruby
RSpec.describe Treasury::TransferGold::Service do
  it { expect(described_class).to have_schema(:arguments) }
  it { expect(described_class).to have_schema(:result) }
end

RSpec.describe GoldTransferredEvent do
  it { expect(described_class).to have_schema(:payload) }
end
```

This catches missing schemas at test time without affecting production behavior.

## Three layers of validation

| Layer | Purpose | When it runs |
| --- | --- | --- |
| **Schema validation** (Servus) | Type safety and structure at the service boundary | Before and after `call` |
| **Business rules** (your `call` method) | Domain-specific constraints | During `call` |
| **Model validation** (ActiveRecord) | Database constraints | At persistence time |

Each layer has a different purpose — don't duplicate validation across them. Schemas catch type and shape errors. Business rules enforce domain logic. Model validation protects the database.
