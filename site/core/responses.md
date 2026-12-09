# Responses

Every Servus service returns a `Response` object with three properties: `success?`, `data`, and `error`. The shape is always the same — callers never have to guess how to inspect the outcome.

## Success

When a service calls `success(...)`, the caller receives a `Response` with the data wrapped in a `DataObject`:

```ruby
result = Treasury::TransferGold::Service.call(
  from_account: crown_account,
  to_account: night_watch_account,
  gold_dragons: 50
)

result.success?          # => true
result.data.transferred  # => 50
result.data.from_balance # => 950
result.data.to_balance   # => 550
result.error             # => nil
```

### DataObject

Any hash passed to `success(...)` is deeply wrapped in a `DataObject`, which wraps the Hash. Read values with dot accessors, at any depth:

```ruby
result.data.transferred    # => 50

# Nested hashes
result.data.transfer.from  # => "crown_account"
result.data.transfer.to    # => "night_watch"

# Arrays of hashes are wrapped too
result.data.entries.first.amount  # => 50
```

## Failure

When a service calls `failure(...)`, the service ends and the caller receives a `Response` with an error:

```ruby
result = Treasury::TransferGold::Service.call(
  from_account: crown_account,
  to_account: crown_account,
  gold_dragons: 50
)

result.success?        # => false
result.failure?        # => true
result.data            # => nil
result.error.code      # => :"treasury.same_account"
result.error.kind      # => :unprocessable
result.error.message   # => "Cannot transfer to the same account"
```

### The error

`result.error` is a `Servus::Error`. It is a value, not an exception, and it knows nothing about HTTP.

| Method | What it gives |
| --- | --- |
| `code` | The stable name of the failure: the full code of an entry in the [error catalog](/features/error-catalog). |
| `kind` | The broad category: `:not_found`, `:conflict`, `:unprocessable` and so on. |
| `message` | Text for a person, resolved in the current locale when read. |
| `data` | Structured detail, wrapped in a `DataObject`. `nil` when the failure carried none. |
| `matches?(name)`, `matches?(kind:)` | Whether `name` is the code or a group the code sits under; or, with `kind:`, whether the error is of that kind. |
| `guard?` | Whether a [guard](/features/guards) produced it. |
| `cause` | The exception [`rescue_from`](/features/error-handling#rescue-from-—-declarative-exception-handling) converted, if any. |
| `to_h` | `{ code:, kind:, message:, data: }`, ready to serialize. |

### Failure with structured data

`failure` accepts a `data:` keyword. The data travels on the error, not on the response:

```ruby
failure(:"payments.card.declined", data: { reason: "insufficient_funds", decline_code: "do_not_honor" })

# Caller can access:
result.error.message            # => "Card declined"
result.error.data.reason        # => "insufficient_funds"
result.error.data.decline_code  # => "do_not_honor"
result.data                     # => nil
```

### Codes and kinds

A failure is named by the full code of an entry your team declares in the [error catalog](/features/error-catalog). The entry gives it its kind:

```ruby
failure(:"accounts.not_found")
```

Kinds are the broad categories Servus ships, plus any you add. See [Error Handling](/features/error-handling#kinds) for the list.

## error!

`error!` is for exceptional situations that should halt execution immediately. Unlike `failure`, it raises an exception, `Servus::Failure`, which carries the failed response. The exception is the subclass for the error's kind, such as `Servus::Failure::Conflict`, so a caller can rescue by kind:

```ruby
# failure ends the service with a Response — the caller branches on it
failure(:"treasury.insufficient_funds")

# error! raises Servus::Failure — execution stops
error!(:"treasury.ledger_unbalanced")
```

Use `failure` for expected business conditions. Use `error!` when something is genuinely wrong and the service cannot continue.

## Composition

If a downstream service fails and the calling service has no better context to add, return that response unchanged:

```ruby
def call
  reserve = Treasury::ReserveFunds::Service.call(account: @account, amount: @amount)
  return reserve unless reserve.success?

  # continue with reserved funds...
end
```

Responses travel through a workflow without re-wrapping. The original error — code, kind, message and data — is preserved for the eventual caller. Each step is written the same way; see [Composition](/core/composition).
