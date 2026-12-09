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
| `NotAcceptableError` | `not_acceptable` |
| `RequestTimeoutError` | `timeout` |
| `ConflictError` | `conflict` |
| `GoneError` | `gone` |
| `PreconditionFailedError` | `precondition_failed` |
| `PayloadTooLargeError` | `too_large` |
| `UnsupportedMediaTypeError` | `unsupported` |
| `UnprocessableEntityError`, `UnprocessableContentError` | `unprocessable` |
| `LockedError` | `locked` |
| `TooManyRequestsError` | `rate_limited` |
| `InternalServerError` | `internal` |
| `NotImplementedError` | `not_implemented` |
| `BadGatewayError` | `bad_gateway` |
| `ServiceUnavailableError` | `unavailable` |
| `GatewayTimeoutError` | `gateway_timeout` |

The full list of kinds is in the [error catalog](/features/error-catalog#kinds). 1.x had a class for every HTTP status; for a status with no default kind, such as 405 for `MethodNotAllowedError`, add one under `kinds:` in the catalog.

An entry's `message` is one String in your default language, interpolated with the failure's `data`. Its translations go in your locale files under `servus.errors.<code>`, as in [I18n](/features/error-catalog#i18n). A message that is not a String stops the catalog from loading with `Servus::Errors::InvalidCatalogError`.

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
| `result.error.is_a?(Servus::Support::Errors::NotFoundError)` | `result.error.matches?(kind: :not_found)` |
| `result.error.api_error` | `result.error.to_h` |
| `result.error.http_status` | `Servus::Errors.catalog.kinds.status(result.error.kind)` |
| `result.data` on a failure | `result.error.data` |

`result.data` is `nil` for a failed response, in an `emits ..., on: :failure` block too. `error.to_h` is `{ code:, kind:, message:, data: }`. The status is an Integer, such as `404`, where `http_status` was a Symbol such as `:not_found`.

`matches?` takes a full code or a group, such as `:"treasury.insufficient_funds"` or `:treasury`, or `kind:`. A name that is in neither form in the catalog raises `UnknownCodeError`.

## 3. `rescue_from`

`use:` takes the full code of a catalog entry, and `failure` in a block takes one too.

```ruby
# 1.x
rescue_from Net::OpenTimeout, use: ServiceUnavailableError

rescue_from Timeout::Error do |exception|
  failure("The ledger timed out", type: ServiceUnavailableError)
end

# 2.0
rescue_from Net::OpenTimeout, use: :"treasury.ledger_unavailable"

rescue_from Timeout::Error do |exception|
  failure(:"treasury.ledger_unavailable")
end
```

- The failure's message comes from the catalog or the kind. It no longer embeds the exception's class and text. The exception is on `error.cause`.
- `rescue_from` without a block requires `use:`. 1.x used `ServiceError`.
- In a block, `failure` ends the block with that failure, and a returned `success` is the response. 1.x took the last `success` or `failure` called, so check any block that calls `success` without returning it.
- A rescued response takes the same path as any other: it is checked against the catalog entry and the failure schema, logged as `failed`, and fires the service's `on: :failure` events. 1.x skipped all three, so a service with failure emitters now emits for rescued exceptions too.
- `rescue_from` covers what the service's `call` raises. 1.x wrapped the whole call, so a `rescue_from StandardError` or `ValidationError` also turned invalid arguments, an invalid result, exceptions from `initialize` and errors while emitting events into failures. Those now raise.

## 4. `error!`

`error!` takes a code, as `failure` does, and raises `Servus::Failure`, which carries the failed `response` and its `error`. 1.x raised the error class itself.

```ruby
# 1.x
error!("Account not found", type: NotFoundError)

rescue Servus::Support::Errors::NotFoundError => e
  # ...

# 2.0
error!(:"accounts.not_found")

rescue Servus::Failure => e
  e.error.matches?(kind: :not_found)
```

The exception raised is the `Servus::Failure` subclass for the kind, such as `Servus::Failure::NotFound`, so `rescue Servus::Failure::NotFound` catches one kind.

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

- `message` is removed, with its String, Symbol, Hash and Proc forms and the `%<name>s` syntax. Move the text to the catalog entry, with `%{name}` placeholders. Translations a Symbol message found under `guards.<name>` move to `servus.errors.<code>` in your locale files.
- A guard with no `error` fails with `servus.guards.failed`, where 1.x used the code `validation_failed`.
- The built-in guards fail with `servus.guards.presence`, `.truthy`, `.falsey` and `.state`, where 1.x used `must_be_present`, `must_be_truthy`, `must_be_falsey` and `invalid_state`. Their messages read as before, and their details are on `error.data`.
- A failed guard is an ordinary failure response. `GuardError` and the `:guard_failure` throw are gone; ask `error.guard?`.
- A guard argument that is `false` or `nil` reads as that value. 1.x raised `NameError` for it.
- `config.include_default_guards = false` takes effect when it is set. 1.x ignored it in an initializer, so an app that set it there kept `enforce_presence!` and the other built-in methods, and loses them in 2.0. Remove the setting if your services call them.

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

A handler that renders ends the action: code after `call_service` does not run. `on.failure` takes full codes, groups or `kind:`, as `matches?` does; `on.failure(kind: :not_found)` handles every failure of a kind. `call_service` still sets `@result`. See [Controllers](/rails/controllers).

- `Servus::Helpers::ControllerHelpers` is now `Servus::Controller`. The Railtie includes it in every controller, as before; remove any `include` of the old module.
- An unhandled `Servus::InvalidArgumentsError` is answered with a 422, where 1.x's `ValidationError` was a 500.

## 7. Renamed constants

| 1.x | 2.0 |
| --- | --- |
| `Servus::Support::Response` | `Servus::Response` |
| `Servus::Support::Errors::ValidationError` | `Servus::ValidationError` |
| `Servus::Support::Errors::SchemaRequiredError` | `Servus::SchemaRequiredError` |
| `Servus::Support::Validator` | `Servus::Schema::Validator` |
| `Servus::Helpers::ControllerHelpers` | `Servus::Controller` |
| `Servus::Testing::ExampleBuilders` | `Servus::Testing::ResponseBuilders` |

A failed schema check raises a subclass of `Servus::ValidationError` that names the check: `InvalidArgumentsError`, `InvalidResultError` or `InvalidEventError`. `rescue Servus::ValidationError` still catches all three.

A response is built with keywords:

```ruby
# 1.x
Servus::Support::Response.new(true, { id: 1 }, nil)

# 2.0
Servus::Response.new(data: { id: 1 })
Servus::Response.new(error: Servus::Errors.build(:"accounts.not_found"))
```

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

`result_schema` and `failure_schema` become `schema_for(:result)` and `schema_for(:failure)`. A `failure` schema checks `error.data`, where the failure's data now lives.

## 9. Background jobs

`call_async` takes only the service's arguments. Scheduling one call goes through `set`, as with ActiveJob's `set(...).perform_later`, and a service's defaults go in an `async` block, evaluated in its job class.

```ruby
# 1.x
class Payments::Charge::Service < Servus::Base
  async queue: :critical, priority: 10 do
    retry_on Net::OpenTimeout, wait: 5.seconds, attempts: 3
  end
end

Payments::Charge::Service.call_async(order_id: 456, queue: :low_priority, wait: 5.minutes)
Reports::Generate::Service.call_async(report_type: :sales, job_options: { wait_until: Date.tomorrow.beginning_of_day })

# 2.0
class Payments::Charge::Service < Servus::Base
  async do
    queue_as :critical
    queue_with_priority 10
    retry_on Net::OpenTimeout, wait: 5.seconds, attempts: 3
  end
end

Payments::Charge::Service.set(queue: :low_priority, wait: 5.minutes).call_async(order_id: 456)
Reports::Generate::Service.set(wait_until: Date.tomorrow.beginning_of_day).call_async(report_type: :sales)
```

- `set` takes `queue:`, `wait:`, `wait_until:` and `priority:`, and raises `ArgumentError` for anything else.
- `job_options:` is removed. Move its `queue`, `wait`, `wait_until` and `priority` into `set`, and drop anything else in it: ActiveJob ignored it.
- `async queue:, priority:` raises `ArgumentError`, and so does `async` without a block. A base service's `async` block still configures every service beneath it.

::: warning A leftover scheduling option is not refused
`call_async(order_id: 456, wait: 5.minutes)` enqueues the job at once, with `wait` as one of the service's arguments. On the worker the service then refuses it, with an unknown keyword or an `InvalidArgumentsError`, unless it takes an argument of that name. Search for `call_async(` and move every `queue:`, `wait:`, `wait_until:`, `priority:` and `job_options:` into `set`.
:::

See [Async Execution](/features/async-execution).

## 10. Events

- `enqueue` raises `ArgumentError` for any option it does not know. It knows `queue:`, `wait:`, `wait_until:`, `priority:`, `if:` and `unless:`, so `job_options:` is refused. The error is raised when the Event class loads.

  ```ruby
  # 1.x
  enqueue SendReceipt::Service, queue: :mailers, job_options: { priority: 5 } do |payload|
    { transfer_id: payload[:transfer_id] }
  end

  # 2.0
  enqueue SendReceipt::Service, queue: :mailers, priority: 5 do |payload|
    { transfer_id: payload[:transfer_id] }
  end
  ```

- A custom router's `Servus::Events::Invocation` takes `queue:`, `wait:`, `wait_until:` and `priority:` in its `options:`, and raises `ArgumentError` for anything else, `job_options:` included. 1.x dropped an option it did not know. Move what `job_options:` held into `options:` itself:

  ```ruby
  # 1.x
  Servus::Events::Invocation.new(service: SendReceipt::Service, params: { transfer_id: 1 },
                                 options: { queue: :mailers, job_options: { priority: 5 } })

  # 2.0
  Servus::Events::Invocation.new(service: SendReceipt::Service, params: { transfer_id: 1 },
                                 options: { queue: :mailers, priority: 5 })
  ```
- `Servus::Events::Bus.emit` is private. Emit an event with a service's `emits` declaration or with its Event class, which enrich and validate the payload first:

  ```ruby
  # 1.x
  Servus::Events::Bus.emit(:gold_transferred_event, { transferred: 50 })

  # 2.0
  GoldTransferredEvent.emit({ transferred: 50 })
  ```

- The 1.0 shims are removed. `invoke` on an Event class is an ordinary `NoMethodError`, and `async:` on `enqueue` is refused as any unknown option is.

`Bus.subscribe_all` is unchanged.

## 11. Lockdown

Lockdown is always on and `config.lockdown_enabled` is removed. It was on by default in 1.x, so only an application that turned it off sees a change: `.new` and the instance `#call` are private, and `Service.call` is the only way to run a service. Remove the setting from your initializer, and change any code or spec that builds a service with `.new` to call it with `.call`.

## 12. Specs

| 1.x | 2.0 |
| --- | --- |
| `config.include Servus::Testing::ExampleBuilders` | `config.include Servus::Testing::ResponseBuilders` |
| `be_service_failure(Servus::Support::Errors::NotFoundError)` | `be_service_failure(kind: :not_found)` |
| `be_guard_failure("insufficient_balance")` | `be_service_failure(:"treasury.insufficient_funds").from_guard` |
| `servus_failure_response("message", type: Servus::Support::Errors::NotFoundError)` | `servus_failure_response(:"accounts.not_found", message: "message")` |
| `guard.test` | `guard.test?` |
| `call_service(Payments::Charge::Service).with(order_id: 456, queue: :low_priority).async` | `call_service(Payments::Charge::Service).with(order_id: 456).async` |

`be_service_failure` and `raise_service_failure` take a full code or a group, or `kind:`, as `matches?` does. Request specs get `raise_service_failure`. See [Testing Services](/testing/services).

The `call_service(...).async` matcher sees `call_async` and `set(...).call_async` alike, and its `.with` names the service's arguments only. A spec that stubs `call_async` on the service itself, as in `expect(Payments::Charge::Service).to receive(:call_async)`, does not see a call made through `set`: use the matcher.

The schema example fixtures are removed: `servus_arguments_example`, `servus_result_example`, `servus_failure_example`, and `Servus::Testing::ExampleExtractor`. Build arguments in the spec, and stub a service with `servus_success_response(data)` or `servus_failure_response(code, message:, data:)`. An `example` or `examples` keyword in a schema is plain JSON Schema now: no Servus feature reads it.

## 13. Generators

- `servus:event` and `servus:guard` write specs to `spec/events` and `spec/guards`. 1.x wrote them to `spec/app/events` and `spec/app/guards`. Existing specs keep working where they are.
- Namespaced events and guards keep the namespace in the path: `app/events/treasury/gold_transferred_event.rb`.

## Smaller changes

- The failure log line reads `<code>: <message>`.
- `require 'servus'` no longer loads the controller helpers. The Railtie loads them.
- The `sig/` RBS stub is removed.

## New in 2.0

Nothing here needs a change on upgrade.

- [Streaming](/features/streaming): a service returns a stream of values, and a controller sends it as a response body or as server-sent events.
- Messages from [I18n](/features/error-catalog#i18n), resolved in the reader's locale.
- `call_service` returns the data and sets `@result`, so one action can [call several services](/rails/controllers#several-services-in-one-action).
- [Instrumentation](/features/instrumentation): `call.servus`, `enqueue.servus` and `emit.servus` notifications.
