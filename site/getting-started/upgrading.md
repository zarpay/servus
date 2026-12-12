# Upgrading to 2.0

Servus 2.0 renames a service's two outcomes and changes how a controller answers. A service **completes** or **declines**; "error" means only an exception, raised by `error!`. A decline is a value with a code and a kind, declared in a YAML catalog, where 1.x's failure used an exception class that carried an HTTP status. Controllers say what each outcome renders, where 1.x rendered JSON for you.

2.0 is a clean break. Nothing from 1.x is deprecated first, so every change below applies as soon as you upgrade. The [changelog](https://github.com/zarpay/servus/blob/main/CHANGELOG.md) lists everything; this page is the order to work in.

## Before you start

- Ruby 3.3 or later and ActiveSupport 8.1 or later are required.
- `json_schemer` is the only schema validator and is a dependency of Servus. Remove `json-schema` from your Gemfile if nothing else uses it, and remove `config.schema_validator` from your initializer.
- Run `rails g servus:install`. It writes an empty code catalog at `config/servus/codes/codes.yml` and an initializer with the new settings commented out. Every decline in 2.0 names an entry in that catalog.

## 1. Complete and decline

A service's outcomes are renamed. Search for each name in the left column, in services, guards, controllers, event declarations and specs:

| 1.4.1 | 2.0 |
| --- | --- |
| `success(data)` | `complete(data)` |
| `failure(message, data:, type:)` | `decline(:"code", message:, data:)` (see [step 2](#_2-declines-name-a-catalog-code)) |
| `failure!(message, data:, type:)` | `decline(:"code", message:, data:)` |
| `result.success?` / `result.failure?` | `result.completed?` / `result.declined?` |
| `result.error` (a `Servus::Support::Errors::ServiceError`) | `result.reason` (a `Servus::Reason`, see [step 3](#_3-reading-a-decline)) |
| `error!(message, type:)`, raising the error class | `error!(:"code")`, raising `Servus::Error` (see [step 5](#_5-error)) |
| `Servus::Support::Errors::*` (`NotFoundError`, ...) | a catalog code and its kind (see [step 2](#_2-declines-name-a-catalog-code)) |
| `emits :x, on: :success` / `on: :failure` | `emits :x, on: :complete` / `on: :decline` (`on: :error!` is unchanged) |
| `Servus::Support::Response.new(true, data, nil)` | `Servus::Response.new(data:)` or `Servus::Response.new(reason:)` |
| `be_service_success` | `be_completed` |
| `be_service_failure(SomeError)` | `be_declined(kind: :some_kind)` |
| `servus_success_response(data)` | `servus_completed_response(data)` |
| `servus_failure_response(message, type:)` | `servus_declined_response(:"code", message:)` |

```ruby
# 1.4.1
class Treasury::TransferGold::Service < Servus::Base
  emits :gold_transferred_event, on: :success

  def call
    return failure("Insufficient funds", type: Servus::Support::Errors::UnprocessableEntityError) if short?

    success(transferred: @gold_dragons)
  end
end

result.success?        # => false
result.error.message   # => "Insufficient funds"

# 2.0
class Treasury::TransferGold::Service < Servus::Base
  emits :gold_transferred_event, on: :complete

  def call
    decline(:"treasury.insufficient_funds", data: { available: from_account.balance }) if short?

    complete(transferred: gold_dragons)
  end
end

result.completed?      # => false
result.reason.message  # => "Only 10 gold dragons available"
```

A call left as it was raises `NoMethodError` the first time it runs (`success`, `failure`, `success?`, `failure?`, `result.error`), and `emits ..., on: :success` raises `ArgumentError` when the class loads. The catalog that `decline` names, and what else changed with it, are the next steps.

## 2. Declines name a catalog code

`decline` and `error!` take the full code of an entry in the [code catalog](/features/code-catalog), not a message and an error class, and the entry gives the decline its kind and message.

```ruby
# 1.x
return failure("Account not found", type: NotFoundError)
return failure("Insufficient funds", data: { available: 10 })

# 2.0
decline(:"treasury.account_not_found")
decline(:"treasury.insufficient_funds", data: { available: 10 })
```

```yaml
# config/servus/codes/codes.yml
codes:
  treasury:
    account_not_found:
      kind: not_found
      message: "Account not found"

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

Anything but a full code raises `Servus::Codes::UnknownCodeError`: a String, a kind such as `:not_found`, or a code without its groups. Every call site you have not changed raises the first time it runs, and the message names the code you probably meant (`Did you mean :"treasury.insufficient_funds"?`).

Work through it one error class at a time: give each decline an entry whose `kind` comes from its class, and move its text to the entry's `message`.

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

The full list of kinds is in the [code catalog](/features/code-catalog#kinds). 1.x had a class for every HTTP status; for a status with no default kind, such as 405 for `MethodNotAllowedError`, add one under `kinds:` in the catalog.

An entry's `message` is one String in your default language, interpolated with the decline's `data`. Its translations go in your locale files under `servus.codes.<code>`, as in [I18n](/features/code-catalog#i18n). A message that is not a String stops the catalog from loading with `Servus::Codes::InvalidCatalogError`.

A one-off text can still be passed with `message:`, which overrides the entry's message for that decline.

### `decline` ends the service

In 1.x, `failure` built a response and `call` had to return it; `failure!` ended the service from anywhere. In 2.0 `decline` ends the service where it is called, and `failure!` is removed.

```ruby
# 1.x
return failure("Insufficient funds") if balance < amount
failure!("Account closed") unless account.open?

# 2.0
decline(:"treasury.insufficient_funds", data: { available: balance }) if balance < amount
decline(:"treasury.account_closed", data: { number: account.number }) unless account.open?
```

Drop the `return` in front of each `failure`, and rename each `failure` and `failure!` to `decline`. Code that built a failure without returning it, to keep it in a variable or return it later, now ends the service at that line.

It is a `throw`, as `failure!` was: `rescue` does not see it, `ensure` runs, and leaving an ActiveRecord `transaction` or `with_lock` block this way commits it.

See [Error Handling](/features/error-handling) and the [Code Catalog](/features/code-catalog).

## 3. Reading a decline

`result.error` is now `result.reason`, a `Servus::Reason`, not an exception.

| 1.x | 2.0 |
| --- | --- |
| `result.error.message` | `result.reason.message` |
| `result.error.is_a?(Servus::Support::Errors::NotFoundError)` | `result.reason.matches?(kind: :not_found)` |
| `result.error.api_error` | `result.reason.to_h` |
| `result.error.http_status` | `Servus::Codes.catalog.kinds.status(result.reason.kind)` |
| `result.data` on a failure | `result.reason.data` |

`result.data` is `nil` for a declined response, in an `emits ..., on: :decline` block too. `reason.to_h` is `{ code:, kind:, message:, data: }`. The status is an Integer, such as `404`, where `http_status` was a Symbol such as `:not_found`.

`matches?` takes a full code or a group, such as `:"treasury.insufficient_funds"` or `:treasury`, or `kind:`. A name that is in neither form in the catalog raises `UnknownCodeError`.

## 4. `rescue_from`

`use:` takes the full code of a catalog entry, and `decline` in a block takes one too.

```ruby
# 1.x
rescue_from Net::OpenTimeout, use: ServiceUnavailableError

rescue_from Timeout::Error do |exception|
  failure("The ledger timed out", type: ServiceUnavailableError)
end

# 2.0
rescue_from Net::OpenTimeout, use: :"treasury.ledger_unavailable"

rescue_from Timeout::Error do |exception|
  decline(:"treasury.ledger_unavailable")
end
```

- The decline's message comes from the catalog or the kind. It no longer embeds the exception's class and text. The exception is on `reason.cause`.
- `rescue_from` without a block requires `use:`. 1.x used `ServiceError`.
- In a block, `decline` ends the block with that decline, and a returned `complete` is the response. 1.x took the last `success` or `failure` called, so check any block that calls `success` without returning it.
- A rescued response takes the same path as any other: it is checked against the catalog entry and the decline schema, logged as `declined`, and fires the service's `on: :decline` events. 1.x skipped all three, so a service with `on: :failure` emitters now emits for rescued exceptions too.
- `rescue_from` covers what the service's `call` raises. 1.x wrapped the whole call, so a `rescue_from StandardError` or `ValidationError` also turned invalid arguments, an invalid result, exceptions from `initialize` and errors while emitting events into failures. Those now raise.
- `rescue_from` never rescues `error!` or a validation error, even `rescue_from StandardError`, also when a called service raised it. 1.x turned them into failures.

  ```ruby
  rescue_from StandardError, use: :"treasury.ledger_unavailable"

  def call
    error!(:"treasury.ledger_unbalanced")
  end

  # 1.x: a failure response
  # 2.0: raises Servus::Error::Internal
  ```

  To turn `error!` into a decline, call `decline` instead. To handle a called service's invalid arguments, fix the call: it is a bug.
- The last declaration that covers an exception wins, as in Rails. 1.x used the first. Put the general declaration first, and the specific one after it. A subclass's declarations now win over its parent's.

  ```ruby
  # 1.x: the first that covers it wins
  rescue_from ActiveRecord::RecordNotFound, use: NotFoundError
  rescue_from StandardError, use: ServiceUnavailableError

  # 2.0: the last that covers it wins
  rescue_from StandardError, use: :"treasury.ledger_unavailable"
  rescue_from ActiveRecord::RecordNotFound, use: :"treasury.account_not_found"
  ```

## 5. `error!`

`error!` takes a code, as `decline` does, and an optional `message:`, and raises `Servus::Error`, which carries the declined `response` and its `reason`. 1.x raised the error class itself. It takes no `data:`: an error is an exception, so pick a code whose catalog message needs no data.

```ruby
# 1.x
error!("Account not found", type: NotFoundError)

rescue Servus::Support::Errors::NotFoundError => e
  # ...

# 2.0
error!(:"treasury.account_not_found")

rescue Servus::Error => e
  e.reason.matches?(kind: :not_found)
```

The exception raised is the `Servus::Error` subclass for the kind, such as `Servus::Error::NotFound`, so `rescue Servus::Error::NotFound` catches one kind.

## 6. Arguments come from the schema

A service declares its arguments in its `arguments` schema, and nowhere else. Servus gives every service the same `initialize`, which sets an instance variable for each property of the schema, and a private reader of the same name. A service no longer writes `initialize` or `attr_reader`.

```ruby
# 1.x
class Treasury::TransferGold::Service < Servus::Base
  schema(
    arguments: {
      type: "object",
      required: ["from_account", "to_account", "gold_dragons"],
      properties: {
        from_account: { type: "object" },
        to_account: { type: "object" },
        gold_dragons: { type: "integer", minimum: 1 }
      }
    }
  )

  def initialize(from_account:, to_account:, gold_dragons:, memo: "")
    @from_account = from_account
    @to_account = to_account
    @gold_dragons = gold_dragons
    @memo = memo
  end

  def call
    from_account.withdraw!(gold_dragons)
    to_account.deposit!(gold_dragons)

    success(transferred: gold_dragons, memo: memo)
  end

  private

  attr_reader :from_account, :to_account, :gold_dragons, :memo
end

# 2.0
class Treasury::TransferGold::Service < Servus::Base
  schema(
    arguments: {
      type: "object",
      required: ["from_account", "to_account", "gold_dragons"],
      properties: {
        from_account: { type: "object" },
        to_account: { type: "object" },
        gold_dragons: { type: "integer", minimum: 1 },
        memo: { type: "string", default: "" }
      }
    }
  )

  def call
    from_account.withdraw!(gold_dragons)
    to_account.deposit!(gold_dragons)

    complete(transferred: gold_dragons, memo: memo)
  end
end
```

For each service:

- Give every keyword of `initialize` a property in the `arguments` schema, if it has none yet. A service without an `arguments` schema takes no arguments.
- Move each keyword's default to the property's `default`. A default that is computed, such as `Time.current`, cannot be a schema default: compute it in `call` or a private method, as in `at || Time.current`.
- Move anything else `initialize` did, such as normalizing a value or loading a record, to `call` or a private method. [`lazily`](/features/lazy-resolvers) still works, on an argument declared in the schema.
- Delete `initialize` and the `attr_reader` line. Each argument already has a private reader, and code that read `@gold_dragons` can read `gold_dragons`.
- A subclass without its own `arguments` schema takes its parent's arguments. A subclass that declares one replaces the parent's, so it lists every argument, the parent's included.

A service that still defines `initialize` raises `Servus::InitializerDefinedError` the first time it is called. Search for `def initialize` under `app/services` to find them.

### Services built with Dry::Initializer

[dry-initializer](https://dry-rb.org/gems/dry-initializer/) writes an `initialize` too, so a service that extends `Dry::Initializer`, or inherits from a base class that does, raises `Servus::InitializerDefinedError` the same way. Move each `option` into the schema, and remove `extend Dry::Initializer`:

```ruby
# 1.x
class Treasury::TransferGold::Service < ApplicationService # extend Dry::Initializer
  option :from_account
  option :to_account
  option :gold_dragons
  option :memo, default: -> { "" }

  def call
    # ...
  end
end

# 2.0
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
    # ...
  end
end
```

`option ..., optional: true` becomes a property that is not in `required`: it is `nil` when not passed. A `type:` coercion, such as `option :gold_dragons, type: proc(&:to_i)`, has no place in the schema, which checks values but does not change them: convert the value in the caller, or in `call`.

### Removed and new errors

- `config.require_service_arguments_schema` is removed: a service either has an arguments schema or takes no arguments. Delete it from your initializer, where it raises `NoMethodError`. `require_service_result_schema` and `require_event_payload_schema` are unchanged.
- An argument the schema does not list raises `ArgumentError` (`unknown keyword: :memo`), even when the schema lets it through. A schema with `additionalProperties: false` refuses it first, with `Servus::InvalidArgumentsError`.
- A handwritten `initialize`, or one from a module, raises `Servus::InitializerDefinedError`.
- A property whose name is not a valid Ruby name, or that would replace a public `Object` method such as `hash`, `class`, `send`, `method` or `display`, or a Servus method such as `complete`, `decline` or `logger`, raises `ArgumentError` the first time the service is called. Rename the argument, and its callers.

Guards follow the same rules: see [step 7](#_7-guards). See [Arguments](/core/service-objects#arguments).

## 7. Guards

A guard is a class with an `arguments` schema and a `verify`, called by name: `SufficientBalanceGuard.enforce!(...)` where 1.x generated `enforce_sufficient_balance!`. Its decline is an ordinary decline, with a code from the catalog.

### Convert each guard

The arguments move from `kwargs` to a `schema arguments:`, as a service's do, and each keeps its reader. `test` becomes `verify`, which returns when the guard passes and calls `decline` with a catalog code when it does not. `http_status`, `error_code` and `message` become the catalog entry, and the `message` block's hash becomes the decline's `data:`.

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
  schema arguments: {
    type: "object",
    required: ["account", "amount"],
    properties: {
      account: { type: "object" },
      amount: { type: "integer" }
    }
  }

  def verify
    return if account.balance >= amount

    decline(:"treasury.insufficient_funds", data: { required: amount, available: account.balance })
  end
end
```

```yaml
# config/servus/codes/codes.yml
codes:
  treasury:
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

- The DSL is removed: `http_status`, `error_code`, `message` (with its String, Symbol, Hash and Proc forms and the `%<name>s` syntax), the `kwargs` hash and the readers 1.x made for any argument it was given, and the instance methods `test`, `message` and `error`. The readers now come from the schema, so an argument without a property has none. A guard still using any of them raises `NoMethodError` when its class loads.
- Move the message to the catalog entry, with `%{name}` placeholders. Each placeholder needs its key in the decline's `data:`, and the data can carry keys the message does not use, such as `required` here. Declare them in the entry's `data` schema. Translations a Symbol message found under `guards.<name>` move to `servus.codes.<code>` in your locale files.
- `verify` may call `decline` from a private method, and may decline with a different code for each way the guard can decline.
- `enforce!` and `passes?` check the arguments against the schema first, and raise `Servus::InvalidArgumentsError` when they break it, a missing required argument included. An argument the schema does not list raises `ArgumentError`, and a guard without a schema takes no arguments.
- A guard does not write `initialize`: one that does raises `Servus::InitializerDefinedError`. `SufficientBalanceGuard.new` is private; run a guard with `enforce!` or `passes?`.

### Change the call sites

The generated `enforce_x!` and `check_x?` methods are removed, with the `Servus::Guards` module that held them. Call the guard's class methods instead, naming the guard in full:

```ruby
# 1.x
enforce_sufficient_balance!(account: from_account, amount: @gold_dragons)
enforce_unsealed_vault!(vault: vault)  # Ledger::UnsealedVaultGuard
return queue_for_review unless check_sufficient_balance?(account: from_account, amount: @gold_dragons)

# 2.0
SufficientBalanceGuard.enforce!(account: from_account, amount: gold_dragons)
Ledger::UnsealedVaultGuard.enforce!(vault: vault)
return queue_for_review unless SufficientBalanceGuard.passes?(account: from_account, amount: gold_dragons)
```

Search for `enforce_` and `check_` to find them. A call left as it was raises `NoMethodError` when it runs.

`enforce!` ends the service from `call`, from any method it calls, from a `stream` block and from a `rescue_from` block. Outside a service, where 1.x had no guard methods at all, it raises `Servus::Error`. `passes?` works anywhere.

### Replace the built-in guards

`PresenceGuard`, `TruthyGuard`, `FalseyGuard` and `StateGuard` are removed, with `enforce_presence!`, `enforce_truthy!`, `enforce_falsey!`, `enforce_state!`, their `check_` versions and the codes they failed with. Write each check as a `decline` with a code of your own:

```ruby
# 1.x
enforce_presence!(sponsor: sponsor)
enforce_truthy!(on: account, check: :open?)
enforce_falsey!(on: account, check: :suspended?)
enforce_state!(on: ledger, check: :status, is: %w[open reconciling])

# 2.0
decline(:"treasury.account_not_found") unless sponsor.present?
decline(:"treasury.account_closed", data: { number: account.number }) unless account.open?
decline(:"treasury.account_suspended", data: { number: account.number }) if account.suspended?
decline(:"treasury.ledger_locked", data: { locked_at: ledger.locked_at }) unless %w[open reconciling].include?(ledger.status)
```

```yaml
# config/servus/codes/codes.yml
codes:
  treasury:
    account_not_found:
      kind: not_found
      message: "Account not found"

    account_closed:
      kind: conflict
      message: "Account %{number} is closed"
      data:
        type: object
        required: [number]
        properties:
          number: { type: string }

    account_suspended:
      kind: forbidden
      message: "Account %{number} is suspended"
      data:
        type: object
        required: [number]
        properties:
          number: { type: string }

    ledger_locked:
      kind: locked
      message: "The ledger is locked"
      data:
        type: object
        required: [locked_at]
        properties:
          locked_at: { type: string }
```

A `check_presence?`, `check_truthy?`, `check_falsey?` or `check_state?` becomes the Ruby condition it tested, such as `ledger.status.in?(%w[open reconciling])`. A check that several services make is worth a guard of its own.

The built-in guards failed with the codes `must_be_present`, `must_be_truthy`, `must_be_falsey` and `invalid_state`, and a guard with no `error_code` with `validation_failed`. A client or spec that matches on those codes needs the codes you give their replacements.

### Settings and loading

- `config.include_default_guards` is removed. Delete it from your initializer, where it raises `NoMethodError`.
- The Railtie no longer requires every `*_guard.rb` under `config.guards_dir`. Guards are named where they are used, so Rails autoloads them like any other class. `config.guards_dir` is now only where `rails g servus:guard` writes them; a guard outside `app/` needs its directory in `config.autoload_paths`.

### Declines, logs and specs

A guard's decline is an ordinary declined response, and nothing marks it as a guard's. `GuardError` and the `:guard_failure` throw are gone, so `result.error.is_a?(Servus::Support::Errors::GuardError)` has no replacement: match the code instead, with `result.reason.matches?(:"treasury.insufficient_funds")`.

- The `guard failed: <message>` log line is gone. A guard's decline is logged as any decline is: `declined in 8.1ms with reason: treasury.insufficient_funds: <message>`.
- The [`call.servus`](/features/instrumentation) outcome of a guard's decline is `:decline`.
- `be_guard_failure` is removed; match the code with `be_declined`. See [step 14](#_14-specs).
- A guard's spec calls `passes?` and `enforce!`, in place of `guard.test` and `guard.error`. See [Testing Guards](/testing/guards).

## 8. Controllers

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
    on.complete { |data| render json: data, status: :created }
  end
end
```

A decline with no handler raises `Servus::Error`. To keep answering every decline with JSON, as 1.x did, rescue it once:

```ruby
class ApplicationController < ActionController::API
  rescue_from Servus::Error do |error|
    render json: { reason: error.reason.to_h }, status: error.status
  end
end
```

The body changes from `{ error: { code:, message: } }` to `{ reason: { code:, kind:, message:, data: } }`. The top-level key is your choice; keep `error:` if clients read it.

A handler that renders ends the action: code after `call_service` does not run. `on.decline` takes full codes, groups or `kind:`, as `matches?` does; `on.decline(kind: :not_found)` handles every decline of a kind. `call_service` still sets `@result`. See [Controllers](/rails/controllers).

- `Servus::Helpers::ControllerHelpers` is now `Servus::Controller`. The Railtie includes it in every controller, as before; remove any `include` of the old module.
- An unhandled `Servus::InvalidArgumentsError` is answered with a 422, where 1.x's `ValidationError` was a 500.

## 9. Renamed constants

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
Servus::Response.new(reason: Servus::Codes.build(:"treasury.account_not_found"))
```

`Servus::Base.before_call`, `.after_call` and `.benchmark` are removed, as are `Validator.load_schema`, `.cache` and `.clear_cache!`.

## 10. Schemas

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

`result_schema` and `failure_schema` become `schema_for(:result)` and `schema_for(:decline)`.

### Failure schemas become decline schemas

`schema failure:` is `schema decline:`. It describes the reason, checked as `{ code:, kind:, data: }`, where 1.x checked the failure's data alone. Move each rule under `properties.data`:

```ruby
# 1.x
schema failure: {
  type: "object",
  required: ["reason"],
  properties: { reason: { type: "string" } }
}

# 2.0
schema decline: {
  type: "object",
  properties: {
    data: {
      type: "object",
      required: ["reason"],
      properties: { reason: { type: "string" } }
    }
  }
}
```

1.x skipped the schema for a failure without data. 2.0 checks every decline, and `data` is `null` for one without data, so the schema above raises `Servus::InvalidResultError` for those. When only some declines carry the data, say which with `if` and `then` on the code:

```ruby
schema decline: {
  type: "object",
  if: { properties: { code: { const: "payments.card.refused" } } },
  then: { properties: { data: { type: "object", required: ["reason"] } } }
}
```

A rule about one code's data, wherever it is used, can move to that code's catalog entry instead, as its `data` schema. The decline schema can now list the codes the service declines with, in a `code` enum. See [Decline schemas](/features/schema-validation#decline-schemas).

## 11. Background jobs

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

### `JobEnqueueError` means the job was not enqueued

`call_async` raises `JobEnqueueError` only when ActiveJob cannot enqueue the job (`ActiveJob::EnqueueError` or `ActiveJob::SerializationError`). Under the `:inline` adapter the service runs inside `call_async`. 1.x wrapped what the service raised as `JobEnqueueError`; 2.0 raises it as itself.

```ruby
# a service whose call raises Timeout::Error, under the :inline adapter
Payments::Charge::Service.call_async(order_id: 456)

# 1.x: raises JobEnqueueError, "Failed to enqueue async job for Payments::Charge::Service: ..."
# 2.0: raises Timeout::Error
```

See [Async Execution](/features/async-execution).

## 12. Events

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

- A custom router's `resolve` takes the event's metadata as a third argument. Add it to the signature, as `resolve(event_name, payload, metadata)`; a router with the two 1.x arguments raises `ArgumentError` when an event is emitted.
- A custom router's `Servus::Events::Invocation` takes `queue:`, `wait:`, `wait_until:` and `priority:` in its `options:`, and raises `ArgumentError` for anything else, `job_options:` included. 1.x dropped an option it did not know. Move what `job_options:` held into `options:` itself:

  ```ruby
  # 1.x
  Servus::Events::Invocation.new(service: SendReceipt::Service, params: { transfer_id: 1 },
                                 options: { queue: :mailers, job_options: { priority: 5 } })

  # 2.0
  Servus::Events::Invocation.new(service: SendReceipt::Service, params: { transfer_id: 1 },
                                 options: { queue: :mailers, priority: 5 })
  ```
- `Servus::Events::Bus.emit` is private. Emit an event with a service's `emits` declaration or with its Event class, which validate the payload first:

  ```ruby
  # 1.x
  Servus::Events::Bus.emit(:gold_transferred_event, { transferred: 50 })

  # 2.0
  GoldTransferredEvent.emit({ transferred: 50 })
  ```

- The default payload of an `on: :decline` or `on: :error!` event is `result.reason`, a `Servus::Reason`, where 1.x passed the error. An `enqueue` block reads `payload.code`, `payload.message` and `payload.data`.

- The 1.0 shims are removed. `invoke` on an Event class is an ordinary `NoMethodError`, and `async:` on `enqueue` is refused as any unknown option is.

### Move the enricher to the context

`config.event_payload_enricher` is removed. What it added to every payload is now each event's [metadata](/features/event-bus#metadata), kept beside the payload: who acted, when, and the chain of calls it came from. Set the actor and your own attributes for every request, and for jobs enqueued outside a request, with [`config.default_context`](/features/context#the-default-context), or with [`Servus.with_context`](/features/context) elsewhere, and read them from the metadata in a subscriber.

```ruby
# 1.x
Servus.configure do |config|
  config.event_payload_enricher = lambda do |payload, event_name:, service:|
    payload.merge(meta: { actor: Current.user&.id })
  end
end

# 2.0
Servus.configure do |config|
  config.default_context = -> { { actor: Current.user&.id } }
end

Servus::Events::Bus.subscribe_all do |event_name, payload, metadata|
  metadata.actor       # => what the enricher put under :meta
  metadata.occurred_at
end
```

The setting raises `NoMethodError` in your initializer until you remove it. Then:

- Remove what the enricher added from each Event's payload `schema`, such as a required `meta` key. Payloads no longer carry it, so a schema that requires it raises `Servus::InvalidEventError`.
- An `enqueue` block that read the added keys reads them from the metadata, its second argument: `enqueue ... do |payload, metadata|`. Its `if:` and `unless:` conditions take it the same way. A service a handler enqueues runs in the context of the code that emitted the event, so it reads the actor from `Servus.context.actor`.
- Pass `with_context` an id or a GlobalID string rather than a record: its values travel with jobs, and a record may be deleted before a job runs.

### `subscribe_all` yields the metadata

The block takes the event name, the payload and the metadata, all positional. The `started_at:`, `finished_at:` and `id:` keywords are gone.

```ruby
# 1.x
Servus::Events::Bus.subscribe_all do |event_name, payload, started_at:, id:, **|
  EventusForwardJob.perform_later(event: event_name.to_s, payload: payload.as_json,
                                  occurred_at: started_at.utc.iso8601(6), event_id: id)
end

# 2.0
Servus::Events::Bus.subscribe_all do |event_name, payload, metadata|
  EventusForwardJob.perform_later(event: event_name.to_s, payload: payload.as_json,
                                  occurred_at: metadata.occurred_at.iso8601(6), event_id: metadata.id)
end
```

`metadata.id` is the event's own id, where `id:` was the notification's. A subscriber that raises no longer reaches the code that emitted the event: its error goes to `Rails.error`, and the other subscribers still run.

### Notification payloads

The `servus.events.<event name>` notification still carries the payload's keys at the top level, as in 1.x, so a subscriber of your own keeps reading `event.payload[:transferred]`. 2.0 adds one key, `metadata`, so an event payload may no longer have a `metadata` key of its own: emitting one raises `ArgumentError`. Rename it in the payload and the event's schema.

The new `emit.servus` notification carries the same keys.

See [Events](/features/event-bus).

## 13. Lockdown

Lockdown is always on and `config.lockdown_enabled` is removed. It was on by default in 1.x, so only an application that turned it off sees a change: `.new` and the instance `#call` are private, and `Service.call` is the only way to run a service. Remove the setting from your initializer, and change any code or spec that builds a service with `.new` to call it with `.call`.

## 14. Specs

| 1.x | 2.0 |
| --- | --- |
| `config.include Servus::Testing::ExampleBuilders` | `config.include Servus::Testing::ResponseBuilders` |
| `be_service_success` | `be_completed` |
| `be_service_failure(Servus::Support::Errors::NotFoundError)` | `be_declined(kind: :not_found)` |
| `be_guard_failure("insufficient_balance")` | `be_declined(:"treasury.insufficient_funds")` |
| `servus_success_response(data)` | `servus_completed_response(data)` |
| `servus_failure_response("message", type: Servus::Support::Errors::NotFoundError)` | `servus_declined_response(:"treasury.account_not_found", message: "message")` |
| `SufficientBalanceGuard.new(account:, amount:).test` | `SufficientBalanceGuard.passes?(account:, amount:)` |
| `expect(guard.error.code).to eq("insufficient_balance")` | `expect { SufficientBalanceGuard.enforce!(account:, amount:) }.to raise_service_error(:"treasury.insufficient_funds")` |
| `call_service(Payments::Charge::Service).with(order_id: 456, queue: :low_priority).async` | `call_service(Payments::Charge::Service).with(order_id: 456).async` |

`be_declined` and `raise_service_error` take a full code or a group, or `kind:`, as `matches?` does. Request specs get `raise_service_error`. See [Testing Services](/testing/services).

`call_service(...)` without `.async` now runs the service and records the call: the caller gets the real response. 1.x stubbed `.call` to return `nil`. A spec that relied on the service not running should stub `.call` with `servus_completed_response(...)`.

The `call_service(...).async` matcher sees `call_async` and `set(...).call_async` alike, and its `.with` names the service's arguments only. A spec that stubs `call_async` on the service itself, as in `expect(Payments::Charge::Service).to receive(:call_async)`, does not see a call made through `set`: use the matcher.

The schema example fixtures are removed: `servus_arguments_example`, `servus_result_example`, `servus_failure_example`, and `Servus::Testing::ExampleExtractor`. Build arguments in the spec, and stub a service with `servus_completed_response(data)` or `servus_declined_response(code, message:, data:)`. An `example` or `examples` keyword in a schema is plain JSON Schema now: no Servus feature reads it.

## 15. Generators

- `servus:event` and `servus:guard` write specs to `spec/events` and `spec/guards`. 1.x wrote them to `spec/app/events` and `spec/app/guards`. Existing specs keep working where they are.
- Namespaced events and guards keep the namespace in the path: `app/events/treasury/gold_transferred_event.rb`.
- Generated classes nest one module per part of the namespace (`module Treasury`, then `module TransferGold`), where 1.x wrote `module Treasury::TransferGold`.
- `servus:service` writes the arguments schema and `call`, with no `initialize` or `attr_reader`.
- `servus:guard` writes a guard with an empty `verify`, and a spec that calls `passes?`.

## Log lines

Servus's log lines come from a subscriber to its [notifications](/features/instrumentation), and read much as they did in 1.x. What changes:

- A completed call logs `completed in 12.4ms`, where 1.x logged `succeeded in 0.012s`, and a decline logs `declined in 8.1ms with reason: <code>: <message>`, where 1.x logged `failed in 0.008s with error: <message>`. Update any log search or alert that matches the old words or the seconds.
- A call that ran database queries adds them: `completed in 12.4ms (5 queries, 1.8ms db)`.
- `Servus::Events::Bus.enable_logging!` is removed. The event line is always written; delete any call to it.
- `config.logging = false` turns every Servus line off, for an application that logs from the notifications itself.
- The bracketed value in an event line is the event's id, `metadata.id`, where 1.x showed the notification id.

See [Logging](/features/logging).

## Smaller changes

- `require 'servus'` no longer loads the controller helpers. The Railtie loads them.
- The `sig/` RBS stub is removed.
- `Servus::Base::Logger`, `Base::Emitter` and `Base::Validator` are removed. A bare `Logger` inside a service now means Ruby's `::Logger`. Use `logger` for the service's logger, or write `Servus::Support::Logger` in full.
- `complete`, `decline`, `error!`, `stream` and `logger` are private on a service instance.
- `Servus::Events::Errors::AnonymousServiceError` is now `Servus::Extensions::Async::Errors::AnonymousServiceError`.
- The emitter's helpers on a service instance, such as `emit_events_for` and `build_event_payload`, are private. They were marked `@api private` in 1.x.

## New in 2.0

Nothing here needs a change on upgrade.

- [Streaming](/features/streaming): a service returns a stream of values, and a controller sends it as a response body or as server-sent events. `stream_validation` and `config.stream_validation` take `:first`, `:all` or `:off`, and raise `ArgumentError` for any other value, a String such as `"all"` included.
- Messages from [I18n](/features/code-catalog#i18n), resolved in the reader's locale.
- `call_service` returns the data and sets `@result`, so one action can [call several services](/rails/controllers#several-services-in-one-action).
- [Instrumentation](/features/instrumentation): `call.servus`, `enqueue.servus`, `emit.servus` and `stream.servus` notifications. `call.servus` carries each call's id, the id of the call it was made in, its correlation id, outcome (`:complete`, `:decline` or `:exception`), the decline's code and duration.
- [Context](/features/context): `Servus.with_context` sets who is acting for every service, event and job a block leads to, and one correlation id ties them together. `config.default_context` sets it for every controller action, with the request id as the correlation id, and for jobs enqueued outside any context.
- The [manifest](/reference/manifest): `Servus.manifest`, `rails servus:manifest` and `rails "servus:describe[Name]"`.
- [Minitest assertions](/testing/minitest): `assert_completed`, `assert_declined` and the rest, one for each RSpec matcher.
- A [RuboCop plugin](/rails/rubocop): `Servus/KnownCode`, `Servus/NoInitialize` and `Servus/UncheckedResponse`.
