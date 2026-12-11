# Call Chain

When you call `Service.call(**args)`, the framework runs a fixed sequence around your `call` instance method. This page explains each step, what happens when it fails, and what you can configure.

## Always use `.call`

```ruby
# Correct — runs the full lifecycle
result = Treasury::TransferGold::Service.call(
  from_account: crown_account,
  to_account: wall_account,
  gold_dragons: 50
)
```

`.call` is the only way to run a service. `.new` and the instance `#call` are private, so nothing can skip the lifecycle:

```ruby
Treasury::TransferGold::Service.new(from_account: crown_account, to_account: wall_account, gold_dragons: 50)
# => raises NoMethodError: private method 'new' called
```

## The chain, step by step

### 1. Start the call

The call gets its own id, the `causation_id` of the [context](/features/context) while it runs, and the [`call.servus`](/features/instrumentation#call-servus) notification starts. Its log subscriber writes the service class name and arguments at `info` level before anything else runs. This means even calls that fail validation are recorded.

```
Calling Treasury::TransferGold::Service with args: {:from_account=>1, :to_account=>2, :gold_dragons=>50}
```

### 2. Validate arguments

If the service defines `schema(arguments: ...)`, the arguments are validated against that JSON Schema. Invalid arguments raise `Servus::InvalidArgumentsError`, a `Servus::ValidationError` — the service is never instantiated.

```ruby
schema(
  arguments: {
    type: "object",
    required: ["from_account", "to_account", "gold_dragons"],
    properties: {
      from_account: { type: ["integer", "object"] },
      to_account: { type: ["integer", "object"] },
      gold_dragons: { type: "integer", minimum: 1 }
    }
  }
)
```

If no schema is defined, this step is skipped.

Because validation runs before your code, the `call` method can trust that the arguments are the right type and shape. No defensive type checks, no nil guards on required fields — the schema already rejected bad input. This keeps `call` focused on the business action itself.

### 3. Instantiate the service

The framework builds the service from its `arguments` schema: each property becomes an instance variable, set to the value passed or the property's `default`, and a private reader. A service does not write `initialize` (see [Arguments](/core/service-objects#arguments)). This is where `lazily` resolvers get their raw values (but don't resolve yet).

### 4. Run your `call` method

Your `call` method runs inside two wrappers:

- **The `call.servus` notification**, which times the whole call.
- **A catch block** — a `decline`, or a [guard's](/features/guards) `enforce!` that does not pass, throws a declined `Response` to it, which ends the service there.

This is the only step you write. Everything else is handled by the framework.

### 5. Validate the result

If the service defines a result schema, the data inside a completed `Response` is validated against it at runtime — every time the service runs.

```ruby
schema(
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
```

A schema violation raises `Servus::InvalidResultError`, a `Servus::ValidationError`. This catches bugs where the service returns data that doesn't match its contract — not just in tests, but in production. If someone changes the `call` method and forgets to return a required field, the schema catches it immediately.

Just like argument validation gives you confidence inside `call`, result validation gives callers confidence in what they receive. The response shape is guaranteed, not assumed.

::: tip Decline schemas
Declined responses skip result validation. A decline's data is validated instead against the `data` schema of its [catalog entry](/features/code-catalog#data-schema), and, if a `schema(decline: ...)` is defined, the reason is validated against that schema as `{ code:, kind:, data: }`. A violation raises `Servus::InvalidResultError`. A decline schema is the place to list the codes a service can decline with:

```ruby
schema(
  decline: {
    type: "object",
    properties: {
      code: { enum: ["payments.card.refused", "payments.card.expired"] }
    }
  }
)
```

See [Decline schemas](/features/schema-validation#decline-schemas).
:::

### 6. Emit events

If the service declares events, the framework fires them after validation passes.

```ruby
class Service < Servus::Base
  emits :gold_transferred_event, on: :complete
  emits :transfer_declined_event, on: :decline
  emits :transfer_error_event, on: :error!
end
```

The payload depends on the trigger:

- **On complete** — the payload is `result.data` (the hash you passed to `complete(...)`)
- **On decline** — the payload is `result.reason.to_h`: `{ code:, kind:, message:, data: }`
- **On error!** — the payload is `result.reason.to_h`. The event is emitted *before* the exception is raised, so handlers can enqueue async work (like alerting) before the error propagates

Complete and decline events only fire after result validation, so handlers never receive invalid data. How handlers subscribe to these events is covered in [Event Bus](/features/event-bus).

### 7. Log the result

The `call.servus` notification ends, and its log subscriber writes the outcome with the call's duration. A response that broke its schema never gets here: it is logged as a validation error instead.

```
Treasury::TransferGold::Service completed in 13.2ms
```

On a decline, the line carries the reason's code and message:

```
Treasury::TransferGold::Service declined in 8.1ms with reason: treasury.insufficient_funds: Only 50 gold dragons available
```

A guard that declines is logged the same way, with its code and message.

## Exception handling

An exception raised by `call` is handed to the service's [`rescue_from`](/features/error-handling) declarations. One the service does not declare is logged and re-raised to the caller. So are Servus's own, `Servus::Error` and `Servus::ValidationError`, which `rescue_from` never rescues.

### `ValidationError`

Logged and re-raised. These are programming errors — bad arguments or a result that violates its schema — not declines. They should never be caught by callers; they indicate a bug in the service or its caller.

```ruby
# Caller passes a string where the schema requires an integer
Treasury::TransferGold::Service.call(from_account: 1, to_account: 2, gold_dragons: "fifty")
# => raises Servus::InvalidArgumentsError:
#    Invalid arguments for Treasury::TransferGold::Service: value at `/gold_dragons` is not an integer

# Log output:
# Treasury::TransferGold::Service validation error: Invalid arguments for Treasury::TransferGold::Service: value at `/gold_dragons` is not an integer
```

### `StandardError`

Any exception from your `call` method that no `rescue_from` declares is logged and re-raised. The log includes the exception class and message, which helps trace errors without swallowing them.

If you want to convert specific exceptions into declined responses instead of letting them propagate, use [`rescue_from`](/features/error-handling):

```ruby
class Service < Servus::Base
  rescue_from ActiveRecord::RecordNotFound, use: :"treasury.account_not_found"
  rescue_from Net::HTTPError, Timeout::Error, use: :"treasury.ledger_unavailable"
end

# Without rescue_from, the exception reaches the caller, and is logged:
# Treasury::TransferGold::Service uncaught exception: ActiveRecord::RecordNotFound - Couldn't find Account with 'id'=999

# With rescue_from:
# result.completed?      # => false
# result.reason.code     # => :"treasury.account_not_found"
# result.reason.kind     # => :not_found
# result.reason.cause    # => #<ActiveRecord::RecordNotFound: Couldn't find Account with 'id'=999>
```

With `rescue_from`, the exception becomes a declined `Response` — the caller gets `result.completed? # => false` instead of an exception. That response goes through the rest of the chain like any other: it is validated against the catalog entry and the decline schema, logged as a `declined` line, and emits the service's decline events.

## `.call_async`

[`.call_async(**args)`](/features/async-execution) enqueues the same lifecycle through ActiveJob. The service runs identically — the only difference is when and where.
