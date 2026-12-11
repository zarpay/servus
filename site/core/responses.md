# Responses

Every Servus service returns a `Response` object with three properties: `completed?`, `data`, and `reason`. The shape is always the same — callers never have to guess how to inspect the outcome.

A service either **completes** or **declines**. Both are ordinary outcomes the caller branches on. Neither is an error: an error is an exception, raised by [`error!`](#error).

## Complete

When a service calls `complete(...)`, the caller receives a `Response` with the data wrapped in a `DataObject`:

```ruby
result = Treasury::TransferGold::Service.call(
  from_account: crown_account,
  to_account: night_watch_account,
  gold_dragons: 50
)

result.completed?        # => true
result.data.transferred  # => 50
result.data.from_balance # => 950
result.data.to_balance   # => 550
result.reason            # => nil
```

### DataObject

Any hash passed to `complete(...)` is deeply wrapped in a `DataObject`, which wraps the Hash. Read values with dot accessors, at any depth:

```ruby
result.data.transferred    # => 50

# Nested hashes
result.data.transfer.from  # => "crown_account"
result.data.transfer.to    # => "night_watch"

# Arrays of hashes are wrapped too
result.data.entries.first.amount  # => 50
```

## Decline

When a service calls `decline(...)`, the service ends and the caller receives a `Response` with a reason:

```ruby
result = Treasury::TransferGold::Service.call(
  from_account: crown_account,
  to_account: crown_account,
  gold_dragons: 50
)

result.completed?      # => false
result.declined?       # => true
result.data            # => nil
result.reason.code     # => :"treasury.same_account"
result.reason.kind     # => :unprocessable
result.reason.message  # => "Cannot transfer to the same account"
```

### The reason

`result.reason` is a `Servus::Reason`. It is a value, not an exception, and it knows nothing about HTTP.

| Method | What it gives |
| --- | --- |
| `code` | The stable name of the decline: the full code of an entry in the [code catalog](/features/code-catalog). |
| `kind` | The broad category: `:not_found`, `:conflict`, `:unprocessable` and so on. |
| `message` | Text for a person, resolved in the current locale when read. |
| `data` | Structured detail, wrapped in a `DataObject`. `nil` when the decline carried none. |
| `matches?(name)`, `matches?(kind:)` | Whether `name` is the code or a group the code sits under; or, with `kind:`, whether the reason is of that kind. |
| `cause` | The exception [`rescue_from`](/features/error-handling#rescue-from-—-declarative-exception-handling) converted, if any. |
| `to_h` | `{ code:, kind:, message:, data: }`, ready to serialize. |

### Decline with structured data

`decline` accepts a `data:` keyword. The data travels on the reason, not on the response:

```ruby
decline(:"payments.card.refused", data: { reason: "insufficient_funds", decline_code: "do_not_honor" })

# Caller can access:
result.reason.message            # => "Card refused"
result.reason.data.reason        # => "insufficient_funds"
result.reason.data.decline_code  # => "do_not_honor"
result.data                      # => nil
```

### Codes and kinds

A decline is named by the full code of an entry your team declares in the [code catalog](/features/code-catalog). The entry gives it its kind:

```ruby
decline(:"treasury.account_not_found")
```

Kinds are the broad categories Servus ships, plus any you add. See [Error Handling](/features/error-handling#kinds) for the list.

## error!

`error!` is for exceptional situations that should halt execution immediately. Unlike `decline`, it raises an exception, `Servus::Error`, which carries the declined response. The exception is the subclass for the reason's kind, such as `Servus::Error::Conflict`, so a caller can rescue by kind:

```ruby
# decline ends the service with a Response — the caller branches on it
decline(:"treasury.insufficient_funds", data: { available: from_account.balance })

# error! raises Servus::Error — execution stops
error!(:"treasury.ledger_unbalanced")
```

Use `decline` for expected business conditions. Use `error!` when something is genuinely wrong and the service cannot continue.

## Composition

If a downstream service declines and the calling service has no better context to add, return that response unchanged:

```ruby
def call
  reserve = Treasury::ReserveFunds::Service.call(account: account, amount: amount)
  return reserve unless reserve.completed?

  # continue with reserved funds...
end
```

Responses travel through a workflow without re-wrapping. The original reason — code, kind, message and data — is preserved for the eventual caller. Each step is written the same way; see [Composition](/core/composition).
