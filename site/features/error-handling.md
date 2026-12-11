# Error Handling

Servus distinguishes between two things: a service that declines, an ordinary outcome its callers handle, and an error, an exception that indicates a bug or an infrastructure issue.

A decline is a value, not an exception. It is named by a **code** your team declares in the [code catalog](/features/code-catalog), and its reason belongs to a **kind**: a broad category such as `:not_found` or `:unprocessable`.

## `decline()` — expected business conditions

Use `decline` when the domain expects the condition — insufficient funds, invalid state, a rule that prevents the action. The caller receives a `Response` and can branch on `completed?`.

`decline` ends the service where it is called. Nothing after it runs, so there is no `return` in front of it:

```ruby
def call
  decline(:"treasury.same_account") if from_account == to_account
  decline(:"treasury.insufficient_funds", data: { available: from_account.balance }) if short?

  from_account.withdraw!(gold_dragons)
  to_account.deposit!(gold_dragons)

  complete(
    transferred: gold_dragons,
    from_balance: from_account.balance,
    to_balance: to_account.balance
  )
end
```

The code is the full code of an entry in the catalog. The entry supplies the kind and the message:

```yaml
# config/servus/errors.yml
errors:
  treasury:
    same_account:
      kind: unprocessable
      message: "Cannot transfer to the same account"

    insufficient_funds:
      kind: unprocessable
      description: The source account cannot cover the transfer.
      message: "Only %{available} gold dragons available"
      data:
        type: object
        required: [available]
        properties:
          available: { type: integer }
          required: { type: integer }
```

Every decline has an entry. A code that is not in the catalog raises `Servus::Codes::UnknownCodeError`. The message suggests the full code when one ends the same way (`Did you mean :"treasury.insufficient_funds"?`), and says so when the name is a kind. Text goes in `message:`, never in the code's place.

### Ending the service from a method

`decline` works anywhere `call` reaches, including a private method, so each check can live in a named method and `call` reads as a list of steps:

```ruby
def call
  distinct_accounts!
  funds_available!

  from_account.withdraw!(gold_dragons)
  to_account.deposit!(gold_dragons)

  complete(transferred: gold_dragons)
end

private

def distinct_accounts!
  decline(:"treasury.same_account") if from_account == to_account
end

def funds_available!
  decline(:"treasury.insufficient_funds", data: { available: from_account.balance }) if from_account.balance < gold_dragons
end
```

A [guard's](/features/guards) `enforce!` ends the service the same way, from anywhere `decline` can.

From `call` or any method it calls, the response is validated against the catalog entry's data schema and the service's decline schema, logged, and emits `on: :decline` events.

It is a `throw`, not an exception. `rescue` inside the service does not catch it, `ensure` still runs, and `rescue_from` never sees it. A `decline` in a nested service ends only that service; the outer one receives a declined `Response`.

::: warning Inside a database transaction
`decline` and a guard's `enforce!` are control flow, not exceptions. Leaving an ActiveRecord `transaction` or `with_lock` block with one **commits** it, as leaving it with `throw`, `return` or `break` does. Run checks before the first write. When writes must be undone, raise: `error!`, or `ActiveRecord::Rollback`.
:::

### Kinds

The most used kinds are below; the [catalog page](/features/code-catalog#kinds) lists them all. The status is what the Rails layer answers with; the core uses the names only.

| Kind | HTTP status |
| --- | --- |
| `:unauthorized` | 401 |
| `:forbidden` | 403 |
| `:not_found` | 404 |
| `:conflict` | 409 |
| `:unprocessable` | 422 |
| `:rate_limited` | 429 |
| `:internal` | 500 |
| `:unavailable` | 503 |

Add your own, or change a status, in the catalog's [`kinds:` section](/features/code-catalog#kinds). A kind is never a decline's code: it comes from the entry.

### Overriding the message

`message:` replaces the catalog's message for one decline:

```ruby
decline(:"treasury.insufficient_funds", data: { available: 10 }, message: "The Iron Bank will not cover this")
```

### Decline with structured data

Use `data:` to attach structured information. A Hash is wrapped in a `DataObject`, and catalog messages are interpolated with it:

```ruby
decline(:"treasury.insufficient_funds", data: { available: 10, required: 50 })

# Caller can access:
result.reason.message         # => "Only 10 gold dragons available"
result.reason.data.available  # => 10
result.reason.data.required   # => 50
```

Decline data lives on the reason. `result.data` is `nil` for a declined response.

## The reason

`result.reason` is a `Servus::Reason`:

```ruby
reason = result.reason

reason.code     # => :"treasury.insufficient_funds"
reason.kind     # => :unprocessable
reason.message  # => "Only 10 gold dragons available"
reason.data     # => { available: 10, required: 50 }, read as reason.data.available
reason.cause    # => nil, or the exception rescue_from converted
reason.to_h     # => { code: ..., kind: ..., message: ..., data: { available: 10, required: 50 } }
```

`matches?` takes a full code, or a group the code sits under, or `kind:`:

```ruby
reason.matches?(:"treasury.insufficient_funds")  # => true, the code
reason.matches?(:treasury)                       # => true, a group
reason.matches?(kind: :unprocessable)            # => true, the kind
```

A name that is neither a code nor a group in the catalog raises `Servus::Codes::UnknownCodeError`, so a typo raises instead of matching nothing. An unknown kind raises `ArgumentError`.

The message is resolved when it is read, so it follows the reader's locale.

## `error!()` — exceptional halts

Use `error!` when something is genuinely broken and the service cannot continue. It takes a code and an optional `message:`, emits any `on: :error!` events, and raises `Servus::Error`:

```ruby
def call
  error!(:"treasury.ledger_unbalanced") unless ledger.balanced?

  # This line never runs if the ledger is broken
  from_account.withdraw!(gold_dragons)
end
```

The exception carries the declined response the service would have ended with, and its reason:

```ruby
begin
  Treasury::TransferGold::Service.call(**params)
rescue Servus::Error => e
  e.reason.code  # => :"treasury.ledger_unbalanced"
  e.reason.kind  # => :internal
  e.response     # => the declined Servus::Response
  e.message      # => "treasury.ledger_unbalanced: Ledger integrity check failed"
end
```

An error is an exception, not an outcome. It carries no `data`, and no schema checks it: neither the catalog entry's `data` schema nor the service's decline schema. Choose a code whose catalog message needs no data, or pass `message:`.

`decline` ends the service with a declined `Response`. `error!` raises. Use `decline` for business conditions the caller can handle. Use `error!` for invariants that should never be normalized away.

## `rescue_from` — declarative exception handling

`rescue_from` converts specific exceptions into responses instead of letting them propagate. This keeps your `call` method free of begin/rescue blocks.

### With a code

Map one or more exception classes to the full code of a catalog entry:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  rescue_from ActiveRecord::RecordNotFound, use: :"treasury.account_not_found"
  rescue_from Net::OpenTimeout, Timeout::Error, use: :"treasury.ledger_unavailable"
end
```

If `ActiveRecord::RecordNotFound` is raised anywhere in `call`, the caller receives:

```ruby
result.completed?      # => false
result.reason.code     # => :"treasury.account_not_found"
result.reason.kind     # => :not_found
result.reason.message  # => "Account not found"
result.reason.cause    # => #<ActiveRecord::RecordNotFound: Couldn't find Account with 'id'=999>
```

The response then takes the same path as any decline: its data is checked against the catalog entry and the service's decline schema, it is logged as `declined`, and the service's `on: :decline` events fire. A `rescue_from` covers what the service's code raises; arguments that break the schema still raise `Servus::InvalidArgumentsError`.

### What `rescue_from` never rescues

`rescue_from` never rescues Servus's own exceptions, even `rescue_from StandardError`:

- `Servus::Error`, from `error!`. A called service's `error!` too.
- `Servus::ValidationError`: invalid arguments, results or stream values. A called service's too, though it is raised inside `call`.

```ruby
class Treasury::Audit::Service < Servus::Base
  rescue_from StandardError, use: :"treasury.audit_failed"

  def call
    Ledger::Check::Service.call(ledger_id: "not an integer")   # raises InvalidArgumentsError
  end
end

Treasury::Audit::Service.call   # => raises Servus::InvalidArgumentsError, not a decline
```

The list is `Servus::Support::Rescuer::NEVER_RESCUED`.

### Which declaration wins

The last declaration that covers the exception wins, as in Rails. Declare the general one first and the specific one after it. A subclass's declarations come after its parent's, so they win:

```ruby
class ApplicationService < Servus::Base
  rescue_from StandardError, use: :"treasury.ledger_unavailable"
end

class Treasury::PostEntry::Service < ApplicationService
  rescue_from ActiveRecord::RecordNotFound, use: :"treasury.account_not_found"   # wins for RecordNotFound
end
```

The message comes from the catalog, not from the exception. The exception's text often holds details a client should not see, so it is kept on `reason.cause` for logs and debugging and never rendered.

### With a block

For more control, provide a block. The block receives the exception and returns a `complete` or calls `decline`:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  rescue_from ActiveRecord::RecordInvalid do |exception|
    decline(:"treasury.invalid_transfer", data: { errors: exception.record.errors.to_hash })
  end
end
```

`decline` in a block takes the same arguments it does in `call` and ends the service the same way. The exception is kept on `reason.cause` here too.

The block runs in a context of its own, not in the service. It cannot read the service's arguments or call its private methods; it raises `NameError` if it tries. It has the exception, `complete`, `decline` and guards.

Blocks can return a `complete` too — this allows recovering from certain exceptions:

```ruby
rescue_from Cache::MissError do |_exception|
  complete(rate: DEFAULT_RATE)
end
```

A block that neither returns a `complete` nor calls `decline` leaves the exception to propagate.

`rescue_from` needs either `use:` or a block.

## Listing the codes a service declines with

A service's [decline schema](/features/schema-validation#decline-schemas) describes the reason's `code`, `kind` and `data`, so a `code` enum lists the codes the service can decline with:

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

  rescue_from Net::OpenTimeout, Timeout::Error, use: :"treasury.ledger_unavailable"
end
```

A decline with a code the enum does not list raises `Servus::InvalidResultError`, whether it comes from `decline`, a guard or `rescue_from`. List the codes the service's guards and `rescue_from` declarations use too.

## When to use what

| Situation | Use | Why |
| --- | --- | --- |
| Business rule prevents the action | `decline(...)` | Caller can handle it — it's an expected outcome |
| A rule several services share | A [guard](/features/guards) | Written once, enforced by name with `SomeGuard.enforce!(...)`, which declines like `decline` |
| Input violates the schema | Schema validation | Caught before `call` runs — see [Schema Validation](/features/schema-validation) |
| External dependency times out | `rescue_from` | Converts infrastructure exceptions into declines the caller can handle
 |
| System invariant is broken | `error!()` or let it raise | The application is in a bad state — don't normalize it |
