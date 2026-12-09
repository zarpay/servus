# Upgrading to 2.0

Servus 2.0 changes how a service fails and how a controller answers. A failure is a value with a code and a kind, declared in a YAML catalog, where 1.x used an exception class that carried an HTTP status. Controllers say what each outcome renders, where 1.x rendered JSON for you.

2.0 is a clean break. Nothing from 1.x is deprecated first, so every change below applies as soon as you upgrade. The [changelog](https://github.com/zarpay/servus/blob/main/CHANGELOG.md) lists everything; this page is the order to work in.

## Before you start

- Ruby 3.3 or later is required.
- `json_schemer` is the only schema validator and is a dependency of Servus. Remove `json-schema` from your Gemfile if nothing else uses it, and remove `config.schema_validator` from your initializer.
- Run `rails g servus:install`. It writes an empty error catalog at `config/servus/errors.yml` and an initializer with the new settings commented out. Every failure in 2.0 names an entry in that catalog.

## 1. Failures name a catalog code

`failure` and `error!` no longer take a message and an error class. They take the full code of an entry in the [error catalog](/features/error-catalog), and the entry gives the failure its kind and message.

```ruby
# 1.x
return failure("Account not found", type: NotFoundError)
return failure("Insufficient funds", data: { available: 10 })

# 2.0
failure(:"accounts.not_found")
failure(:"treasury.insufficient_funds", data: { available: 10 })
```

```yaml
# config/servus/errors.yml
errors:
  accounts:
    not_found:
      kind: not_found
      message: "Account not found"
  treasury:
    insufficient_funds:
      kind: unprocessable
      message: "Only %{available} gold dragons available"
```

Anything but a full code raises `Servus::Errors::UnknownCodeError`: a String, a kind such as `:not_found`, or a code without its groups. Every call site you have not changed fails loudly the first time it runs, and the message names the code you probably meant (`Did you mean :"treasury.insufficient_funds"?`).

Work through it one error class at a time: give each failure an entry whose `kind` comes from its class, and move its text to the entry's `message`.

| 1.x class | 2.0 kind |
| --- | --- |
| `ServiceError` | `bad_request` |
| `BadRequestError` | `bad_request` |
| `AuthenticationError`, `UnauthorizedError` | `unauthorized` |
| `ForbiddenError` | `forbidden` |
| `NotFoundError` | `not_found` |
| `ConflictError` | `conflict` |
| `UnprocessableEntityError` | `unprocessable` |
| `TooManyRequestsError` | `rate_limited` |
| `InternalServerError` | `internal` |
| `ServiceUnavailableError` | `unavailable` |

The full list of kinds is in the [error catalog](/features/error-catalog#kinds). 1.x had a class for every HTTP status; for a status with no default kind, add one under `kinds:` in the catalog.

A one-off text can still be passed with `message:`, which overrides the entry's message for that failure.

### `failure` ends the service

In 1.x, `failure` built a response and `call` had to return it; `failure!` ended the service from anywhere. In 2.0 `failure` ends the service where it is called, and `failure!` is removed.

```ruby
# 1.x
return failure("Insufficient funds") if balance < amount
failure!("Account closed") unless account.open?

# 2.0
failure(:"treasury.insufficient_funds", data: { available: balance }) if balance < amount
failure(:"accounts.closed") unless account.open?
```

Drop the `return` in front of each `failure`, and rename each `failure!`. Code that built a failure without returning it, to keep it in a variable or return it later, now ends the service at that line.

It is a `throw`, as `failure!` was: `rescue` does not see it, `ensure` runs, and leaving an ActiveRecord `transaction` or `with_lock` block this way commits it.

See [Error Handling](/features/error-handling) and the [Error Catalog](/features/error-catalog).

## 2. Reading a failure

`result.error` is a `Servus::Error`, not an exception.

| 1.x | 2.0 |
| --- | --- |
| `result.error.message` | `result.error.message` |
| `result.error.is_a?(NotFoundError)` | `result.error.matches?(kind: :not_found)` |
| `result.error.api_error` | `result.error.to_h` |
| `result.error.http_status` | `Servus::Errors.catalog.kinds.status(result.error.kind)` |
| `result.data` on a failure | `result.error.data` |

`result.data` is `nil` for a failed response. `error.to_h` is `{ code:, kind:, message:, data: }`.

`matches?` takes a full code or a group, such as `:"treasury.insufficient_funds"` or `:treasury`, or `kind:`. A name that is in neither form in the catalog raises `UnknownCodeError`.

## 3. `rescue_from`

`use:` takes the full code of a catalog entry.

```ruby
# 1.x
rescue_from Net::OpenTimeout, use: ServiceUnavailableError

# 2.0
rescue_from Net::OpenTimeout, use: :"treasury.ledger_unavailable"
```

- The failure's message comes from the catalog or the kind. It no longer embeds the exception's class and text. The exception is on `error.cause`.
- `rescue_from` without a block requires `use:`.
- In a block, `failure` ends the block with that failure, and a returned `success` is the response. 1.x took the last `success` or `failure` called, so check any block that calls `success` without returning it.

## 4. `error!`

`error!` raises `Servus::Failure`, which carries the failed `response` and its `error`. 1.x raised the error class itself.

```ruby
# 1.x
rescue Servus::Support::Errors::NotFoundError => e
  # ...

# 2.0
rescue Servus::Failure => e
  e.error.matches?(kind: :not_found)
```

## 5. Guards

A guard defines `test?` and declares the catalog code it fails with. Its message comes from the catalog, like every other failure's. The `error` block returns the error's data, which the catalog message interpolates.

```ruby
# 1.x
class SufficientBalanceGuard < Servus::Guard
  http_status 422
  error_code "insufficient_balance"

  message "Insufficient balance: need %{required}, have %{available}" do
    { required: amount, available: account.balance }
  end

  def test
    account.balance >= amount
  end
end

# 2.0
class SufficientBalanceGuard < Servus::Guard
  error :"treasury.insufficient_funds" do
    { required: amount, available: account.balance }
  end

  def test?
    account.balance >= amount
  end
end
```

```yaml
# config/servus/errors.yml
errors:
  treasury:
    insufficient_funds:
      kind: unprocessable
      message: "Insufficient balance: need %{required}, have %{available}"
```

- `message` is removed, with its String, Symbol, Hash and Proc forms and the `%<name>s` syntax. Move the text to the catalog entry, with `%{name}` placeholders, and its translations to your locale files.
- A guard with no `error` fails with `servus.guards.failed`.
- The built-in guards fail with `servus.guards.presence`, `.truthy`, `.falsey` and `.state`. Their details are on `error.data`, and their messages are in Servus's built-in catalog.
- A failed guard is an ordinary failure response. `GuardError` and the `:guard_failure` throw are gone; ask `error.guard?`.

## 6. Controllers

`run_service` and `render_service_error` are removed. Use `call_service` and say what each outcome renders.

```ruby
# 1.x
def create
  run_service(Treasury::TransferGold::Service, transfer_params)
  render json: @result.data, status: :created if @result.success?
end

# 2.0
def create
  call_service(Treasury::TransferGold::Service, transfer_params) do |on|
    on.success { |data| render json: data, status: :created }
  end
end
```

A failure with no handler raises `Servus::Failure`. To keep answering every failure with JSON, as 1.x did, rescue it once:

```ruby
class ApplicationController < ActionController::API
  rescue_from Servus::Failure do |failure|
    render json: { error: failure.error.to_h }, status: failure.status
  end
end
```

The error body changes from `{ code:, message: }` to `{ code:, kind:, message:, data: }`.

A handler that renders ends the action: code after `call_service` does not run. `on.failure` takes full codes, groups or `kind:`, as `matches?` does; `on.failure(kind: :not_found)` handles every failure of a kind. See [Controllers](/rails/controllers).

## 7. Renamed constants

| 1.x | 2.0 |
| --- | --- |
| `Servus::Support::Response` | `Servus::Response` |
| `Servus::Support::Errors::ValidationError` | `Servus::ValidationError` |
| `Servus::Support::Errors::InvalidArgumentsError` | `Servus::InvalidArgumentsError` |
| `Servus::Support::Errors::InvalidResultError` | `Servus::InvalidResultError` |
| `Servus::Support::Errors::InvalidEventError` | `Servus::InvalidEventError` |
| `Servus::Support::Errors::SchemaRequiredError` | `Servus::SchemaRequiredError` |
| `Servus::Support::Validator` | `Servus::Schema::Validator` |

`Servus::Base.before_call`, `.after_call` and `.benchmark` are removed, as are `Validator.load_schema`, `.cache` and `.clear_cache!`.

## 8. Schemas

`json_schemer` reads a `pattern` as ECMAScript, so `^...$` covers the whole value. Ruby-only syntax such as `\A`, `\z` and `\h` raises: write `^`, `$` and `[0-9a-fA-F]`. `ValidationError` messages use `json_schemer`'s wording, so update any spec that matches on the text.

`schema_for` is the only way to read a class's compiled schema, and `Servus::Schema.ref` is removed:

```ruby
# 1.x
Treasury::TransferGold::Service.arguments_schema
GoldTransferredEvent.payload_schema
Servus::Schema.ref("core", "$defs", "amount")

# 2.0
Treasury::TransferGold::Service.schema_for(:arguments)
GoldTransferredEvent.schema_for(:payload)
{ "$ref" => "#/core/$defs/amount" }
```

`result_schema`, `failure_schema` and `stream_schema` become `schema_for(:result)`, `schema_for(:failure)` and `schema_for(:stream)`.

## 9. Specs

| 1.x | 2.0 |
| --- | --- |
| `config.include Servus::Testing::ExampleBuilders` | `config.include Servus::Testing::ResponseBuilders` |
| `be_service_failure(NotFoundError)` | `be_service_failure(kind: :not_found)` |
| `be_guard_failure` | `be_service_failure(:"treasury.insufficient_funds").from_guard` |
| `servus_failure_response("message", type: NotFoundError)` | `servus_failure_response(:"accounts.not_found", message: "message")` |
| `guard.test` | `guard.test?` |

`be_service_failure` and `raise_service_failure` take a full code or a group, or `kind:`, as `matches?` does. Request specs get `raise_service_failure`. See [Testing Services](/testing/services).

The schema example fixtures are removed: `servus_arguments_example`, `servus_result_example`, `servus_failure_example`, and `Servus::Testing::ExampleExtractor`. Build arguments in the spec, and stub a service with `servus_success_response(data)` or `servus_failure_response(code, message:, data:)`. An `example` or `examples` keyword in a schema is plain JSON Schema now: no Servus feature reads it.

## 10. Generators

- `servus:event` and `servus:guard` write specs to `spec/events` and `spec/guards`. 1.x wrote them to `spec/app/events` and `spec/app/guards`. Existing specs keep working where they are.
- Namespaced events and guards keep the namespace in the path: `app/events/treasury/gold_transferred_event.rb`.

## 11. Events

- `Servus::Events::Bus.emit` is private. Emit an event with a service's `emits` declaration or with its Event class, which enrich and validate the payload first:

  ```ruby
  # 1.x
  Servus::Events::Bus.emit(:gold_transferred_event, { transferred: 50 })

  # 2.0
  GoldTransferredEvent.emit({ transferred: 50 })
  ```

- The 1.0 shims are removed. `invoke` on an Event class is an ordinary `NoMethodError`, and `async:` on `enqueue` no longer has its own message.
- `enqueue` raises `ArgumentError` for any option it does not know. It knows `queue:`, `wait:`, `wait_until:`, `priority:`, `job_options:`, `if:` and `unless:`. The error is raised when the Event class loads.

`Bus.subscribe_all` is unchanged.

## 12. Lockdown

Lockdown is always on and `config.lockdown_enabled` is removed. `.new` and the instance `#call` are private, so `Service.call` is the only way to run a service. Remove the setting from your initializer, and change any spec that builds a service with `.new` to call it with `.call`.

## 13. From an earlier 2.0 build

Code written against the 2.0 branch before its release used some forms that 2.0 removes, so that each thing has one way to be done. Each one raises or is refused, except `Response#then`.

| Earlier 2.0 build | 2.0 |
| --- | --- |
| `failure(kind: :conflict, message: "Account is closed")` | `failure(:"accounts.closed")`, with a catalog entry |
| `failure(:not_found)`, a kind as the code | `failure(:"accounts.not_found")` |
| `failure(:insufficient_funds)`, looked up from the namespace | `failure(:"treasury.insufficient_funds")` |
| `out.fail!(:"treasury.ledger_locked")` in a `stream` block | `failure(:"treasury.ledger_locked")` |
| `config.error_catalog = :strict` | Remove it: the catalog is always strict |
| `kind: invalid` | `kind: unprocessable` |
| `error.matches?(:declined)`, the last part of a code | `error.matches?(:"payments.card.declined")` |
| `error.matches?(:not_found)`, a kind | `error.matches?(kind: :not_found)` |
| `on.failure(:not_found)` | `on.failure(kind: :not_found)` |
| `be_service_failure(:unprocessable)` | `be_service_failure(kind: :unprocessable)` |
| `rescue_from Timeout::Error, use: :unavailable` | `rescue_from Timeout::Error, use: :"treasury.ledger_unavailable"` |
| `servus_failure_response(kind: :not_found)` | `servus_failure_response(:"accounts.not_found")` |
| `message:` in the catalog as one string per locale | One string in the default language; translations under `servus.errors.<code>` in your locale files |
| `handle_response(result) { \|on\| ... }` | `call_service`, or branch on `result.success?` |
| `X.call(...).then { \|data\| Y.call(...) }` | `result = X.call(...)`, then `return result unless result.success?` |

A catalog message that is not a String stops the catalog from loading with `Servus::Errors::InvalidCatalogError`.

`Response#then` and `handle_response` are removed. Composition is explicit, as in [Composition](/core/composition):

```ruby
# earlier 2.0 build
Treasury::ReserveFunds::Service.call(**params)
  .then { |reserve| Ravens::DispatchReceipt::Service.call(transfer_id: reserve.transfer_id) }

# 2.0
reserve = Treasury::ReserveFunds::Service.call(**params)
return reserve unless reserve.success?

Ravens::DispatchReceipt::Service.call(transfer_id: reserve.data.transfer_id)
```

::: warning A leftover `.then` does not raise
With `Response#then` gone, `.then` falls through to Ruby's `Kernel#then`, which yields the receiver. A leftover chain runs its block with the **Response**, not the data, and runs it after a failure too. Search for `.then` on service results and rewrite each chain.
:::

## Smaller changes

- The failure log line reads `<code>: <message>`.
- `require 'servus'` no longer loads the controller helpers. The Railtie loads them.
- The `sig/` RBS stub is removed.

## New in 2.0

Nothing here needs a change on upgrade.

- [Streaming](/features/streaming): a service returns a stream of values, and a controller sends it as a response body or as server-sent events.
- Messages from [I18n](/features/error-catalog#i18n), resolved in the reader's locale.
- `call_service` returns the data and sets `@result`, so one action can [call several services](/rails/controllers#several-services-in-one-action).
