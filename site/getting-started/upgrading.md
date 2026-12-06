# Upgrading to 2.0

Servus 2.0 changes how a service fails and how a controller answers. A failure is a value with a code and a kind, declared in a YAML catalog, where 1.x used an exception class that carried an HTTP status. Controllers say what each outcome renders, where 1.x rendered JSON for you.

2.0 is a clean break. Nothing from 1.x is deprecated first, so every change below applies as soon as you upgrade. The [changelog](https://github.com/zarpay/servus/blob/main/CHANGELOG.md) lists everything; this page is the order to work in.

## Before you start

- Ruby 3.3 or later is required.
- `json_schemer` is the only schema validator and is a dependency of Servus. Remove `json-schema` from your Gemfile if nothing else uses it, and remove `config.schema_validator` from your initializer.
- Run `rails g servus:install`. It writes an empty error catalog at `config/servus/errors.yml` and an initializer with the new settings commented out.

## 1. Failures name a code or a kind

`failure`, `failure!` and `error!` no longer take a message and an error class.

```ruby
# 1.x
failure("Account not found", type: NotFoundError)
failure("Insufficient funds", data: { available: 10 })

# 2.0
failure(kind: :not_found, message: "Account not found")
failure(:insufficient_funds, data: { available: 10 })
```

A String in the first position raises `Servus::Errors::UnknownCodeError`, so every call site you have not changed fails loudly the first time it runs.

The quickest route is mechanical: replace each error class with its kind and move the text to `message:`.

| 1.x class | 2.0 kind |
| --- | --- |
| `ServiceError` | `:bad_request` |
| `BadRequestError` | `:bad_request` |
| `AuthenticationError`, `UnauthorizedError` | `:unauthorized` |
| `ForbiddenError` | `:forbidden` |
| `NotFoundError` | `:not_found` |
| `ConflictError` | `:conflict` |
| `UnprocessableEntityError` | `:unprocessable` |
| `TooManyRequestsError` | `:rate_limited` |
| `InternalServerError` | `:internal` |
| `ServiceUnavailableError` | `:unavailable` |

The full list of kinds is in the [error catalog](/features/error-catalog#kinds). 1.x had a class for every HTTP status; for a status with no default kind, add one under `kinds:` in the catalog.

Then give the failures your clients depend on a code, one at a time:

```yaml
# config/servus/errors.yml
errors:
  treasury:
    insufficient_funds:
      kind: unprocessable
      message: "Only %{available} gold dragons available"
```

```ruby
failure(:insufficient_funds, data: { available: 10 })
```

See [Error Handling](/features/error-handling) and the [Error Catalog](/features/error-catalog).

## 2. Reading a failure

`result.error` is a `Servus::Error`, not an exception.

| 1.x | 2.0 |
| --- | --- |
| `result.error.message` | `result.error.message` |
| `result.error.is_a?(NotFoundError)` | `result.error.matches?(:not_found)` |
| `result.error.api_error` | `result.error.to_h` |
| `result.error.http_status` | `Servus::Errors.catalog.kinds.status(result.error.kind)` |
| `result.data` on a failure | `result.error.data` |

`result.data` is `nil` for a failed response. `error.to_h` is `{ code:, kind:, message:, data: }`.

## 3. `rescue_from`

`use:` takes a code or a kind.

```ruby
# 1.x
rescue_from Net::OpenTimeout, use: ServiceUnavailableError

# 2.0
rescue_from Net::OpenTimeout, use: :unavailable
```

- The failure's message comes from the catalog or the kind. It no longer embeds the exception's class and text. The exception is on `error.cause`.
- `rescue_from` without a block requires `use:`.
- A block's return value is the response. 1.x took the last `success` or `failure` called, so check any block that calls one without returning it.

## 4. `error!`

`error!` raises `Servus::Failure`, which carries the failed `response` and its `error`. 1.x raised the error class itself.

```ruby
# 1.x
rescue Servus::Support::Errors::NotFoundError => e
  # ...

# 2.0
rescue Servus::Failure => e
  e.error.matches?(:not_found)
```

## 5. Guards

A guard defines `test?` and declares the code it fails with.

```ruby
# 1.x
class SufficientBalanceGuard < Servus::Guard
  http_status 422
  error_code "insufficient_balance"

  def test
    account.balance >= amount
  end
end

# 2.0
class SufficientBalanceGuard < Servus::Guard
  error :insufficient_balance

  def test?
    account.balance >= amount
  end
end
```

- A guard with no `error` fails with the kind `:unprocessable`.
- The built-in guards fail with `servus.guards.presence`, `.truthy`, `.falsey` and `.state`.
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

A handler that renders ends the action: code after `call_service` does not run. See [Controllers](/rails/controllers).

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

`Servus::Base.before_call`, `.after_call` and `.benchmark` are removed, as are `Validator.load_schema`, `.cache` and `.clear_cache!`. Read a compiled schema with `Service.schema_for(:arguments)`.

## 8. Schemas

`json_schemer` reads a `pattern` as ECMAScript, so `^...$` covers the whole value. Ruby-only syntax such as `\A`, `\z` and `\h` raises: write `^`, `$` and `[0-9a-fA-F]`. `ValidationError` messages use `json_schemer`'s wording, so update any spec that matches on the text.

## 9. Specs

| 1.x | 2.0 |
| --- | --- |
| `be_service_failure(NotFoundError)` | `be_service_failure(:not_found)` |
| `be_guard_failure` | `be_service_failure(:code).from_guard` |
| `servus_failure_response("message", type: NotFoundError)` | `servus_failure_response(kind: :not_found, message: "message")` |
| `guard.test` | `guard.test?` |

`servus_failure_example` returns a response whose example is on `error.data`. Request specs get `raise_service_failure`. See [Testing Services](/testing/services).

## 10. Generators

- `servus:event` and `servus:guard` write specs to `spec/events` and `spec/guards`. 1.x wrote them to `spec/app/events` and `spec/app/guards`. Existing specs keep working where they are.
- Namespaced events and guards keep the namespace in the path: `app/events/treasury/gold_transferred_event.rb`.

## Smaller changes

- The failure log line reads `<code>: <message>`.
- `require 'servus'` no longer loads the controller helpers. The Railtie loads them.
- The `sig/` RBS stub is removed.

## New in 2.0

Nothing here needs a change on upgrade.

- [Streaming](/features/streaming): a service returns a stream of values, and a controller sends it as a response body or as server-sent events.
- [Strict mode](/features/error-catalog#strict-mode): refuse any failure that is not in the catalog.
- Messages from [I18n](/features/error-catalog#i18n), resolved in the reader's locale.
- `Response#then` to chain calls, and `call_service` returning data so one action can [call several services](/core/composition).
