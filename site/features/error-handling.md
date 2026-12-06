# Error Handling

Servus distinguishes between two kinds of problems: business failures that callers should handle, and system exceptions that indicate bugs or infrastructure issues.

A business failure is a value, not an exception. It is named by a **code** your team declares in the [error catalog](/features/error-catalog), and it belongs to a **kind**: a broad category such as `:not_found` or `:unprocessable`.

## `failure()` — expected business conditions

Use `failure` when the domain expects the condition — insufficient funds, invalid state, a rule that prevents the action. The caller receives a `Response` and can branch on `success?`.

```ruby
def call
  return failure(:same_account) if from_account == to_account
  return failure(:insufficient_funds, data: { available: from_account.balance }) if short?

  from_account.withdraw!(@gold_dragons)
  to_account.deposit!(@gold_dragons)

  success(
    transferred: @gold_dragons,
    from_balance: from_account.balance,
    to_balance: to_account.balance
  )
end
```

The code is a Symbol. The catalog entry supplies the kind and the message:

```yaml
# config/servus/errors.yml
errors:
  treasury:
    same_account:
      kind: unprocessable
      message: "Cannot transfer to the same account"
    insufficient_funds:
      kind: unprocessable
      message: "Only %{available} gold dragons available"
```

A short code such as `:insufficient_funds` is looked up from the service's namespace outwards, so `Treasury::TransferGold::Service` finds `treasury.insufficient_funds`. See [how codes are looked up](/features/error-catalog#short-codes).

A code that is in no catalog file raises `Servus::Errors::UnknownCodeError`, with a suggestion when a similar code exists.

### Failure without a code

Not every failure needs a catalog entry on day one. Name a kind instead:

```ruby
return failure(kind: :not_found, message: "Account not found")
return failure(kind: :forbidden)   # message defaults to "Forbidden"
return failure(:not_found)         # a kind also works in the code's place
```

The error's `code` is then the kind itself. Teams that want every failure catalogued can turn this off with [`config.error_catalog = :strict`](/features/error-catalog#strict-mode).

A name that is neither a code nor a kind raises `Servus::Errors::UnknownCodeError`. That includes a String in the code's place: text goes in `message:`.

### Kinds

The most used kinds are below; the [catalog page](/features/error-catalog#kinds) lists them all. The status is what the Rails layer answers with; the core uses the names only.

| Kind | HTTP status |
| --- | --- |
| `:unauthorized` | 401 |
| `:forbidden` | 403 |
| `:not_found` | 404 |
| `:conflict` | 409 |
| `:invalid` | 422 |
| `:unprocessable` | 422 |
| `:rate_limited` | 429 |
| `:internal` | 500 |
| `:unavailable` | 503 |

Add your own, or change a status, in the catalog's [`kinds:` section](/features/error-catalog#kinds).

### Overriding the message

`message:` replaces the catalog's message for one failure:

```ruby
failure(:insufficient_funds, message: "The Iron Bank will not cover this")
```

### Failure with structured data

Use `data:` to attach structured information. A Hash is wrapped in a `DataObject`, and catalog messages are interpolated with it:

```ruby
failure(:insufficient_funds, data: { available: 10, required: 50 })

# Caller can access:
result.error.message         # => "Only 10 gold dragons available"
result.error.data.available  # => 10
result.error.data.required   # => 50
```

Failure data lives on the error. `result.data` is `nil` for a failed response.

## The error

`result.error` is a `Servus::Error`:

```ruby
error = result.error

error.code     # => :"treasury.insufficient_funds"
error.kind     # => :unprocessable
error.message  # => "Only 10 gold dragons available"
error.data     # => #<DataObject available: 10, required: 50>
error.guard?   # => false, true when a guard produced it
error.cause    # => nil, or the exception rescue_from converted
error.to_h     # => { code: ..., kind: ..., message: ..., data: { available: 10, required: 50 } }
```

`matches?` answers for the code, any group the code sits under, the code without its groups, or the kind:

```ruby
error.matches?(:"treasury.insufficient_funds")  # => true
error.matches?(:treasury)                       # => true
error.matches?(:insufficient_funds)             # => true
error.matches?(:unprocessable)                  # => true
```

The message is resolved when it is read, so it follows the reader's locale.

## `failure!()` — ending the service from a check

`failure` only ends the service when `call` returns it. `failure!` ends it from anywhere `call` reaches, including a private method, so each check can live in a named method and `call` reads as a list of steps:

```ruby
def call
  distinct_accounts!
  funds_available!

  from_account.withdraw!(@gold_dragons)
  to_account.deposit!(@gold_dragons)

  success(transferred: @gold_dragons)
end

private

def distinct_accounts!
  return unless from_account == to_account

  failure!(:same_account)
end

def funds_available!
  return if from_account.balance >= @gold_dragons

  failure!(:insufficient_funds, data: { available: from_account.balance })
end
```

It takes the same arguments as `failure`, and the caller cannot tell the two apart: the response is logged, validated against the failure schema, and emits `on: :failure` events exactly as a returned one does.

It is a `throw`, not an exception. `rescue` inside the service does not catch it, `ensure` still runs, and `rescue_from` never sees it. A `failure!` in a nested service ends only that service; the outer one receives a failed `Response`, as it would from a returned failure.

::: warning Inside a database transaction
Leaving an ActiveRecord `transaction` or `with_lock` block with `failure!` **commits** it, because no exception was raised. Run checks before the first write, or raise (for example `ActiveRecord::Rollback`) when the writes must be undone.
:::

## `error!()` — exceptional halts

Use `error!` when something is genuinely broken and the service cannot continue. It takes the same arguments as `failure`, emits any `on: :error!` events, and raises `Servus::Failure`:

```ruby
def call
  error!(:ledger_unbalanced) unless ledger.balanced?

  # This line never runs if the ledger is broken
  from_account.withdraw!(@gold_dragons)
end
```

The exception carries the response the service would have returned:

```ruby
begin
  Treasury::TransferGold::Service.call(**params)
rescue Servus::Failure => e
  e.error.code   # => :"treasury.ledger_unbalanced"
  e.error.kind   # => :internal
  e.response     # => the failed Servus::Response
  e.message      # => "treasury.ledger_unbalanced: Ledger integrity check failed"
end
```

`failure` returns a `Response`. `error!` raises. Use `failure` for business conditions the caller can handle. Use `error!` for invariants that should never be normalized away.

## `rescue_from` — declarative exception handling

`rescue_from` converts specific exceptions into responses instead of letting them propagate. This keeps your `call` method free of begin/rescue blocks.

### With a code or kind

Map one or more exception classes to a catalog code, or to a kind:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  rescue_from ActiveRecord::RecordNotFound, use: :account_not_found
  rescue_from Net::OpenTimeout, Timeout::Error, use: :unavailable
end
```

If `ActiveRecord::RecordNotFound` is raised anywhere in `call`, the caller receives:

```ruby
result.success?       # => false
result.error.code     # => :"treasury.account_not_found"
result.error.kind     # => :not_found
result.error.message  # => "Account not found"
result.error.cause    # => #<ActiveRecord::RecordNotFound: Couldn't find Account with 'id'=999>
```

The message comes from the catalog, not from the exception. The exception's text often holds details a client should not see, so it is kept on `error.cause` for logs and debugging and never rendered.

### With a block

For more control, provide a block. The block receives the exception and returns a `success` or a `failure`:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  rescue_from ActiveRecord::RecordInvalid do |exception|
    failure(:invalid, data: { errors: exception.record.errors.to_hash })
  end
end
```

`failure` in a block takes the same arguments it does in `call`, and short codes are looked up the same way. The exception is kept on `error.cause` here too.

Blocks can return a `success` too — this allows recovering from certain exceptions:

```ruby
rescue_from Cache::MissError do |_exception|
  success(rate: DEFAULT_RATE)
end
```

A block that returns neither leaves the exception to propagate.

`rescue_from` needs either `use:` or a block.

## When to use what

| Situation | Use | Why |
| --- | --- | --- |
| Business rule prevents the action | `failure(...)` | Caller can handle it — it's an expected outcome |
| The same, checked in a helper method | `failure!(...)` | Ends the service without threading a return value back to `call` |
| Input violates the schema | Schema validation | Caught before `call` runs — see [Schema Validation](/features/schema-validation) |
| External dependency times out | `rescue_from` | Converts infrastructure exceptions into caller-friendly failures |
| System invariant is broken | `error!()` or let it raise | The application is in a bad state — don't normalize it |
