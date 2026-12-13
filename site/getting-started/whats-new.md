# What's new in Servus 2.0

Every change in 2.0, one section at a time. Each section says what changed and why in one line, then shows the code: `1.x` next to `2.0` where something changed, `2.0` alone where something is new. To upgrade an application step by step, use [Upgrading to 2.0](/getting-started/upgrading).

Every code on this page comes from the [example catalog](/reference/example-catalog).

## Complete and decline

A service either **completes** or **declines** with a code. Both are ordinary outcomes. "Error" now means one thing: an exception, raised by `error!`. An agent reading "failure" or "error" assumes something broke; a decline is the service answering no, on purpose.

::: code-group

```ruby [1.x]
def call
  return failure("Insufficient funds", data: { available: 10 }) if short?

  success(transferred: gold_dragons)
end

result.success?         # => false
result.failure?         # => true
result.error.message    # => "Insufficient funds"
```

```ruby [2.0]
def call
  decline(:"treasury.insufficient_funds", data: { available: 10 }) if short?

  complete(transferred: gold_dragons)
end

result.completed?       # => false
result.declined?        # => true
result.reason.message   # => "Only 10 gold dragons available"
```

:::

| 1.x | 2.0 |
| --- | --- |
| `success(data)` | `complete(data)` |
| `failure(...)` | `decline(:"code", message:, data:)` |
| `success?` / `failure?` | `completed?` / `declined?` |
| `result.error` | `result.reason`, a `Servus::Reason` |
| `emits ..., on: :success` / `on: :failure` | `on: :complete` / `on: :decline` (`on: :error!` is unchanged) |
| `be_service_success` / `be_service_failure` | `be_completed` / `be_declined` |
| `servus_success_response` / `servus_failure_response` | `servus_completed_response` / `servus_declined_response` |
| `error!(...)` raises the error class | `error!(:"code")` raises `Servus::Error` |

## The big idea: one explicit path per job

2.0 is aimed at agents as much as people, so every job has one way to be done, and a wrong guess fails loudly instead of half-working.

| Job | 1.x | 2.0 |
| --- | --- | --- |
| Decline | `return failure(msg, type:)`, `failure!`, an error class | `decline(:"code")`, from anywhere |
| Say how a decline looks | an exception class with an HTTP status | an entry in the YAML code catalog |
| Declare arguments | `initialize`, `attr_reader`, a schema, or `Dry::Initializer` | the `arguments` schema |
| Check a precondition | `enforce_x!`, `check_x?`, four built-in guards | `SomeGuard.enforce!` / `SomeGuard.passes?` |
| Run a service | `.call`, or `.new.call` with lockdown off | `.call` |
| Answer in a controller | `run_service` renders JSON for you | `call_service` with a handler per outcome |
| Schedule a job | `call_async(queue:)`, `job_options:`, `async queue:` | `set(queue:).call_async(...)`, `async do ... end` |
| Emit an event | `emits`, `Event.emit`, `Bus.emit` | `emits`, `Event.emit` |
| Read a schema | `arguments_schema`, `schema_for`, `Schema.ref` | `schema_for(:arguments)`, `{ "$ref" => ... }` |
| Validate | `json-schema` or `json_schemer` | `json_schemer` |

An agent can read all of it without running anything, through the [manifest](#the-manifest).

### Requirements

- Ruby 3.3 or later.
- `json_schemer` is the only validator, and a dependency. `json-schema` and `config.schema_validator` are removed.
- The `sig/` RBS stub is removed.

## Services and arguments

A service's arguments come from its `arguments` schema and nowhere else: no `initialize`, no `attr_reader`.

::: code-group

```ruby [1.x]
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
```

```ruby [2.0]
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

:::

Each property becomes an instance variable and a private reader: the value passed, else its `default`, else `nil`. The rules are strict:

```ruby
Treasury::TransferGold::Service.call(from_account:, to_account:, gold_dragons: 5, note: "x")
# => ArgumentError: unknown keyword: :note

class Treasury::Legacy < Servus::Base
  def initialize(amount:) = @amount = amount
end
Treasury::Legacy.call(amount: 1)
# => Servus::InitializerDefinedError: Treasury::Legacy defines its own initialize (in Treasury::Legacy). ...

schema arguments: { type: "object", properties: { hash: { type: "string" } } }
# => ArgumentError: ... has an argument named "hash", which would replace Object#hash. Rename the argument.

Treasury::TransferGold::Service.new
# => NoMethodError: private method `new' called ...
```

- A service without an `arguments` schema takes no arguments. A computed default, such as `Time.current`, goes in `call`.
- `Dry::Initializer` writes an `initialize` too, so it raises `InitializerDefinedError`: move each `option` into the schema.
- Lockdown is always on: `.new` and the instance `#call` are private, and `Service.call` is the only way in. `config.lockdown_enabled` is removed.
- `config.require_service_arguments_schema` is removed.
- `Servus::Base.before_call`, `.after_call` and `.benchmark` are removed; the steps of a call live in `Servus::Call`.
- `Base::Logger`, `Base::Emitter` and `Base::Validator` are removed, so a bare `Logger` in a service is Ruby's again. Use `logger`.

## Responses and declines

`decline` names a catalog code and ends the service wherever it is called. `failure!` is gone.

```ruby
# 1.x (error classes from Servus::Support::Errors)
return failure("Account not found", type: NotFoundError)
return failure("Insufficient funds", data: { available: 10 }) if balance < amount
failure!("Account closed") unless account.open?

# 2.0
decline(:"treasury.account_not_found")
decline(:"treasury.insufficient_funds", data: { available: balance }) if balance < amount
decline(:"treasury.account_closed", data: { number: account.number }) unless account.open?
```

It is a `throw`, so it works from a private method, a `stream` block or a `rescue_from` block. `message:` overrides the catalog's message for one decline.

`result.reason` is a `Servus::Reason`, a value, not an exception:

```ruby
result = Treasury::TransferGold::Service.call(from_account: crown, to_account: watch, gold_dragons: 50)

result.data             # => nil (decline data lives on the reason)
result.reason           # => #<Servus::Reason treasury.insufficient_funds (unprocessable) "Only 5 gold dragons available">
result.reason.data      # => { available: 5, required: 50 }
result.reason.to_h      # => { code: :"treasury.insufficient_funds", kind: :unprocessable,
                        #      message: "Only 5 gold dragons available", data: { available: 5, required: 50 } }

result.reason.matches?(:"treasury.insufficient_funds") # => true, the code
result.reason.matches?(:treasury)                      # => true, a group
result.reason.matches?(kind: :unprocessable)           # => true, the kind
```

| 1.x | 2.0 |
| --- | --- |
| `result.error.is_a?(NotFoundError)` | `result.reason.matches?(kind: :not_found)` |
| `result.error.api_error` | `result.reason.to_h` |
| `result.error.http_status` (`:not_found`) | `Servus::Codes.catalog.kinds.status(result.reason.kind)` (`404`) |
| `result.data` on a failure | `result.reason.data` |
| `Servus::Support::Response.new(true, { id: 1 }, nil)` | `Servus::Response.new(data: { id: 1 })` |
| — | `Servus::Response.new(reason: Servus::Codes.build(:"treasury.account_not_found"))` |
| — | `result.reason.cause`: the exception `rescue_from` turned into this reason |

### `error!`

`error!` takes a code and raises `Servus::Error`, one subclass per kind, carrying the declined response.

```ruby
# 1.x
error!("Ledger integrity check failed", type: InternalServerError)
rescue Servus::Support::Errors::InternalServerError => e

# 2.0
error!(:"treasury.ledger_unbalanced")
rescue Servus::Error => e
  e.class              # => Servus::Error::Internal
  e.status             # => 500
  e.reason.code        # => :"treasury.ledger_unbalanced"
  e.response.declined? # => true
```

`error!` takes `message:` but no `data:`: an error is an exception, and no schema checks it.

## The code catalog

Codes are declared once, in YAML under `config/servus/codes/`: a code, a kind (which carries the HTTP status), a message, a note for the team and a schema for the data.

```yaml
# config/servus/codes/codes.yml
kinds:
  legal_hold: 451          # add a kind, or change a status

codes:
  account_frozen:
    kind: legal_hold
    message: "This account is frozen by court order"

  treasury:                # a group: codes are dotted paths
    insufficient_funds:    # treasury.insufficient_funds
      kind: unprocessable
      description: The source account cannot cover the transfer.   # for the team, never shown
      message: "Only %{available} gold dragons available"          # interpolated with the data
      data:                                                         # the decline's data is checked
        type: object
        required: [available]
        properties:
          available: { type: integer }
          required: { type: integer }
```

```bash
rails g servus:install   # writes config/servus/codes/codes.yml and config/initializers/servus.rb
```

A code that is not in the catalog raises the first time it runs, with a suggestion:

```ruby
decline(:insufficient_funds)
# => Servus::Codes::UnknownCodeError: :insufficient_funds is not a code in the code catalog.
#    Did you mean :"treasury.insufficient_funds"?

decline(:not_found)
# => UnknownCodeError: :not_found is not a code in the code catalog. It is a kind: name a catalog
#    code whose kind is :not_found, or match it with kind:.

decline("Account not found")   # a 1.x message
# => UnknownCodeError: "Account not found" is not a code in the code catalog.
#    Did you mean :"treasury.account_not_found"?
```

A catalog that cannot be used as written stops loading, naming the file and the code:

```ruby
# Servus::Codes::InvalidCatalogError:
# /app/config/servus/codes/codes.yml: treasury.insufficient_funds has no kind:. An entry takes kind:,
# message:, description:, data:; a group holds only entries and groups.
```

Also: `DuplicateCodeError` (one code in two files) and `UnknownKindError`, both `InvalidCatalogError`s.

Translations come from I18n, resolved in the reader's locale:

```yaml
# config/locales/es.yml
es:
  servus:
    codes:
      treasury:
        insufficient_funds: "Solo quedan %{available} dragones de oro"
```

```ruby
reason = Servus::Codes.build(:"treasury.insufficient_funds", data: { available: 10 })
reason.message                               # => "Only 10 gold dragons available"
I18n.with_locale(:es) { reason.message }     # => "Solo quedan 10 dragones de oro"
```

- Default kinds cover the common statuses, `bad_request` (400) to `gateway_timeout` (504): `not_found`, `conflict`, `unprocessable`, `rate_limited`, `internal`, `unavailable` and more. See [Kinds](/features/code-catalog#kinds).
- `config.codes_path` takes a path or a glob, relative to `config.root`. The default is `"config/servus/codes/**/*.yml"`.
- `Servus::Codes.build(code, message:, data:)` builds the reason a decline would carry.
- The whole `Servus::Support::Errors` hierarchy is removed (`ServiceError`, `NotFoundError`, `GuardError`, ...). The [upgrade guide](/getting-started/upgrading#_2-declines-name-a-catalog-code) maps each class to a kind.

## `rescue_from`

`use:` takes a code, and the exception is kept on `reason.cause` instead of in the message.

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

```ruby
result = Treasury::PostEntry::Service.call(**entry_params)   # its call raised Timeout::Error
result.reason       # => #<Servus::Reason treasury.ledger_unavailable (unavailable) "The ledger is unavailable. Try again shortly">
result.reason.cause # => #<Timeout::Error: execution expired>
```

- `decline` in a block takes `data:` and `message:`, and ends the block. Otherwise the response is what the block returns (1.x took the last `success` or `failure` called).
- `rescue_from` without a block requires `use:` (1.x defaulted to `ServiceError`).
- A rescued exception's decline is validated, logged as `declined` and fires `on: :decline` events, like any other. 1.x skipped all three.
- It covers only what `call` raises. Invalid arguments, an exception in `initialize` and a result that breaks its schema now raise to the caller.

It never rescues `error!` or a validation error, a called service's included. The last declaration that covers the exception wins, as in Rails (1.x used the first):

```ruby
class ApplicationService < Servus::Base
  rescue_from StandardError, use: :"treasury.ledger_unavailable"
end

class Treasury::PostEntry::Service < ApplicationService
  rescue_from ActiveRecord::RecordNotFound, use: :"treasury.account_not_found"   # declared later: wins

  def call
    error!(:"treasury.ledger_unbalanced") unless ledger.balanced?   # raises Servus::Error, never rescued
    # ...
  end
end
```

- A block runs on its own, not in the service: it cannot read the service's arguments or private methods.

## Guards

A guard is a class with an `arguments` schema and a `verify`, called by name. Its decline is an ordinary decline with a catalog code.

::: code-group

```ruby [1.x]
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

# in a service
enforce_sufficient_balance!(account: from_account, amount: @gold_dragons)
check_sufficient_balance?(account: from_account, amount: @gold_dragons)
```

```ruby [2.0]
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

# in a service, or anywhere
SufficientBalanceGuard.enforce!(account: from_account, amount: gold_dragons)
SufficientBalanceGuard.passes?(account: from_account, amount: gold_dragons)
```

:::

```ruby
SufficientBalanceGuard.passes?(account: crown, amount: 5)    # => true
SufficientBalanceGuard.passes?(account: crown, amount: 50)   # => false

# In a service: ends it with the guard's decline, from call, a method, a stream or a rescue_from block
result.reason  # => #<Servus::Reason treasury.insufficient_funds (unprocessable) "Only 10 gold dragons available">

# Outside a service: raises
SufficientBalanceGuard.enforce!(account: crown, amount: 50)  # => Servus::Error::Unprocessable

SufficientBalanceGuard.passes?(account: crown)
# => Servus::InvalidArgumentsError: Invalid arguments for SufficientBalanceGuard:
#    object at root is missing required properties: amount
```

- The DSL is removed: `http_status`, `error_code`, `message`, `kwargs`, `test`, and the instance `message` and `error`. `Servus::Support::MessageResolver` too.
- The generated `enforce_<name>!` / `check_<name>?` methods are removed, with the `Servus::Guards` module.
- The built-in guards are removed: `PresenceGuard`, `TruthyGuard`, `FalseyGuard`, `StateGuard`, and `config.include_default_guards`. Write each as a `decline`:

```ruby
# 1.x
enforce_presence!(sponsor: sponsor)
enforce_truthy!(on: account, check: :open?)

# 2.0
decline(:"treasury.account_not_found") unless sponsor.present?
decline(:"treasury.account_closed", data: { number: account.number }) unless account.open?
```

- `GuardError`, the `:guard_failure` throw and the `guard failed:` log line are gone. A guard's decline logs like any decline.
- `Guard.new` is private, and a guard that writes `initialize` raises `InitializerDefinedError`, as a service does.
- Guard data is validated against the catalog entry's `data` schema. A guard enforced in a `rescue_from` block keeps the exception as its `cause`.
- Rails autoloads guards like any class: the Railtie no longer requires `config.guards_dir`, which is now only where the generator writes.

## Schemas

Schemas are read by `json_schemer` as draft-07, and a `decline` schema (1.x: `failure`) describes the whole reason.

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

A `decline` schema is checked against `{ code:, kind:, data: }`, so data rules move under `properties.data`. A `code` enum lists every way a service can decline:

```ruby
# 1.x: checked the data alone, and skipped failures without data
schema failure: { type: "object", required: ["reason"], properties: { reason: { type: "string" } } }

# 2.0: checks every decline
schema decline: {
  type: "object",
  properties: {
    code: { enum: ["payments.card.refused", "payments.card.expired"] },
    data: { type: "object", properties: { reason: { type: "string" } } }
  }
}
```

```ruby
# a decline with a code the enum does not list
# => Servus::InvalidResultError: Invalid decline treasury.account_not_found from Treasury::Close:
#    value at `/code` is not one of: ["treasury.account_closed"]

# data that breaks the catalog entry's data schema
# => Servus::InvalidResultError: Invalid data for decline treasury.insufficient_funds from Treasury::Bad:
#    value at `/available` is not an integer
```

- A failed check raises a subclass of `Servus::ValidationError` that names it: `InvalidArgumentsError`, `InvalidResultError`, `InvalidStreamError`, `InvalidEventError`. `rescue Servus::ValidationError` still catches them all.
- `pattern` is ECMAScript: `^...$` covers the whole value, and `\A`, `\z`, `\h` raise. Messages use `json_schemer`'s wording.
- Draft-07 brings `if` / `then` / `else`. Its new formats (`date`, `time`, `iri`, ...) and `contentEncoding` / `contentMediaType` stay unchecked.
- A decline schema's data rule now applies to declines whose `data` is `null`; scope it with `if` on the code.
- A response is validated before its outcome is logged, so a broken one logs once, as a validation error.
- Renamed: `Servus::Support::Validator` → `Servus::Schema::Validator` (`load_schema`, `cache`, `clear_cache!` removed); `Servus::Support::Errors::ValidationError` → `Servus::ValidationError`; `SchemaRequiredError` → `Servus::SchemaRequiredError`.

## Controllers

The action says what each outcome renders; Servus no longer renders anything.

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
    on.decline(:"treasury.insufficient_funds") { |reason| render json: { reason: reason.to_h }, status: :unprocessable_entity }
  end
end
```

A decline with no handler raises `Servus::Error`. To answer every decline with one JSON shape, rescue it once:

```ruby
class ApplicationController < ActionController::API
  rescue_from Servus::Error do |error|
    render json: { reason: error.reason.to_h }, status: error.status
  end
end
```

```
# 1.x body, 422: failure("Insufficient funds", type: UnprocessableEntityError)
{"error":{"code":"unprocessable_entity","message":"Insufficient funds"}}

# 2.0 body, 422
{"reason":{"code":"treasury.insufficient_funds","kind":"unprocessable","message":"Only 10 gold dragons available","data":{"available":10}}}
```

`call_service` returns the data, so one action can call several services in order:

```ruby
def create
  transfer = call_service(Treasury::TransferGold::Service, transfer_params)
  entry    = call_service(Ledger::RecordEntry::Service, transferred: transfer[:transferred])

  render json: { transfer:, entry: }
end
```

- `on.decline` takes full codes, groups or `kind:`, tried in order; with no name it matches every decline. A name not in the catalog raises when declared.
- A handler that renders or redirects ends the action. `after_action` callbacks still run.
- `call_service` works in a `before_action` too: a handler that renders there stops the callback chain, as any render in a callback does.
- A handler whose `respond_to` has no branch for the request's format raises the decline as `Servus::Error`.
- Rails knows the status of each `Servus::Error` subclass, so an unhandled decline gets the right error page. `Servus::InvalidArgumentsError` is a 422 (1.x's `ValidationError` was a 500).
- `run_service`, `render_service_error` and `Servus::Helpers::ControllerHelpers` are removed; the Railtie includes `Servus::Controller`.

## Streaming

New: a service can return a stream of values, and a controller sends it as a body or as server-sent events.

```ruby
class Reports::LedgerExport::Service < Servus::Base
  schema(
    arguments: { type: "object", required: %w[range], properties: { range: {} } },
    stream: { type: "object", required: %w[id amount] }   # checks the first value by default
  )

  def call
    decline(:"reports.too_large") if range.count > 366   # before streaming: an ordinary decline

    stream do |out|
      Ledger.where(date: range).find_each do |row|
        decline(:"treasury.ledger_locked", data: { locked_at: row.locked_at }) if row.locked?
        out << row.slice(:id, :amount)
      end
    end
  end
end

stream = Reports::LedgerExport::Service.call(range:).data   # a Servus::Stream; nothing has run yet
stream.to_a    # => [{ id: 1, amount: 10 }, { id: 2, amount: 20 }]   the block runs now
stream.reason  # => #<Servus::Reason treasury.ledger_locked (locked) "The ledger is locked">
```

```ruby
class LedgerExportsController < ApplicationController
  include ActionController::Live

  def show
    call_service Reports::LedgerExport::Service, report_params do |on|
      on.complete { |stream| stream_sse stream, event: "row" }
      # or: stream_body(stream, content_type: "text/csv") { |row| CSV.generate_line(row.values) }
    end
  end
end
```

```
event: row
data: {"id":1,"amount":50}

event: decline
data: {"code":"treasury.ledger_locked","kind":"locked","message":"The ledger is locked","data":{"locked_at":"2026-12-10T09:00:00Z"}}
```

- `decline`, a guard's `enforce!` or a declared `rescue_from` exception ends the stream, and `stream_sse` sends the `decline` event (named so it cannot clash with EventSource's own `error` event). An undeclared exception ends the events with no `decline` event.
- An exception from the reader reaches the reader as itself, and a transaction around the writes rolls back.
- The block runs in the context of the call that returned the stream, however late it is read: the request's actor and correlation id, with that call as its cause.
- `stream_sse` sends a Hash as JSON and a String as it is.
- `stream_validation :all`, `:first` (default) or `:off` per service; `config.stream_validation` for all. Any other value raises `ArgumentError`. A bad stream value raises `Servus::InvalidStreamError`.
- A read logs `... streamed 3 values` or `... stream declined after 2 values with reason: ...`, and sends `stream.servus`.

## Async jobs

`call_async` takes only the service's arguments; scheduling goes through `set`, as with ActiveJob.

```ruby
# 1.x
class Payments::Charge::Service < Servus::Base
  async queue: :critical, priority: 10
end

Payments::Charge::Service.call_async(order_id: 456, queue: :low_priority, wait: 5.minutes)
Reports::Generate::Service.call_async(report_type: :sales, job_options: { wait_until: Date.tomorrow })

# 2.0
class Payments::Charge::Service < Servus::Base
  async do
    queue_as :critical
    queue_with_priority 10
  end
end

Payments::Charge::Service.set(queue: :low_priority, wait: 5.minutes).call_async(order_id: 456)
Reports::Generate::Service.set(wait_until: Date.tomorrow).call_async(report_type: :sales)
```

```ruby
Payments::Charge::Service.set(job_options: {})
# => ArgumentError: unknown scheduling option :job_options for Payments::Charge::Service.set.
#    Known: :wait, :wait_until, :queue, :priority
```

::: warning A leftover option is not refused by call_async
`call_async(order_id: 456, wait: 5.minutes)` enqueues at once and passes `wait` to the service as an argument. Search for `call_async(` and move `queue:`, `wait:`, `wait_until:`, `priority:` and `job_options:` into `set`.
:::

- A service may now have an argument called `queue`, `wait`, `wait_until` or `priority`.
- `call_async` raises `JobEnqueueError` only when the job cannot be enqueued. Under the `:inline` adapter the service's own exception reaches the caller as itself (1.x wrapped it).
- `job_options:` is removed from `call_async`, `enqueue` and a router's `Invocation`. `async` without a block raises `ArgumentError`.
- Fixed: `async` in a class body works in development without requiring `ActiveJob::Base`, and the async and lazy-resolver error classes load with `require 'servus'`, so `rescue_from` can name them early.

## Events and metadata

Every event now carries metadata beside its payload: who, when and what caused it.

```ruby
# 1.x
Servus::Events::Bus.subscribe_all do |event_name, payload, started_at:, id:, **|
  forward(event_name, payload, occurred_at: started_at, event_id: id)
end

# 2.0
Servus::Events::Bus.subscribe_all do |event_name, payload, metadata|
  forward(event_name, payload, occurred_at: metadata.occurred_at, event_id: metadata.id)
end
```

```ruby
Servus.with_context(actor: "gid://treasury/User/7", correlation_id: "req-42", tenant: "acme") do
  Treasury::TransferGold::Service.call(**transfer_params)   # emits :gold_transferred_event
end

# metadata in the subscriber:
metadata.name            # => :gold_transferred_event
metadata.actor           # => "gid://treasury/User/7"
metadata.attributes      # => { tenant: "acme" }
metadata.service         # => "Treasury::TransferGold::Service"
metadata.correlation_id  # => "req-42"
# also: id, occurred_at, causation_id
```

`config.event_payload_enricher` is removed; what it added is the metadata now:

```ruby
# 1.x
config.event_payload_enricher = ->(payload, event_name:, service:) { payload.merge(meta: { actor: Current.user&.id }) }

# 2.0
config.default_context = -> { { actor: Current.user&.id } }   # read it as metadata.actor
```

```ruby
# 1.x
Servus::Events::Bus.emit(:gold_transferred_event, { transferred: 50 })
event.payload[:transferred]               # in a servus.events.<name> subscriber

# 2.0
GoldTransferredEvent.emit({ transferred: 50 })   # Bus.emit is private; this validates the payload
event.payload[:transferred]               # unchanged; the notification adds event.payload[:metadata]
```

What decides an event's reactions gets the metadata too, as a second argument when it names one:

```ruby
enqueue Ledger::RecordEntry::Service, unless: ->(_payload, metadata) { metadata.actor.nil? } do |payload, metadata|
  { transfer_id: payload[:transfer_id], by: metadata.actor, at: metadata.occurred_at }
end
```

```ruby
# 1.x: a router of your own
def resolve(event_name, payload)

# 2.0
def resolve(event_name, payload, metadata)   # two arguments raise ArgumentError when an event is emitted
```

- `enqueue` raises `ArgumentError` when the Event class loads for an option other than `queue:`, `wait:`, `wait_until:`, `priority:`, `if:`, `unless:`. A router's `Invocation` refuses unknown options too (1.x dropped them).
- A `subscribe_all` subscriber that raises no longer reaches the emitting code: its error goes to `Rails.error`, and the other subscribers still run.
- `on: :success` and `on: :failure` are `on: :complete` and `on: :decline`. The default `on: :decline` / `on: :error!` payload is `result.reason`, a `Servus::Reason`: an `enqueue` block reads `payload.code` and `payload.data`.
- `Bus.registered_events` lists every registered Event class.
- Removed: the 1.0 shims (`Event.invoke`, the `enqueue(async:)` error). The emitter's helpers on a service (`emit_events_for`, `build_event_payload`, ...) are private.

## Context

New: `Servus.with_context` sets who is acting, and one correlation id, for every service, event and job a block leads to.

```ruby
Servus.with_context(actor: "gid://treasury/User/7", correlation_id: "req-42", tenant: "acme") do
  Treasury::TransferGold::Service.call(**transfer_params)
end

# inside any service the block calls:
Servus.context.actor           # => "gid://treasury/User/7"
Servus.context.attributes      # => { tenant: "acme" }
Servus.context.correlation_id  # => "req-42"
Servus.context.causation_id    # => the id of this call
```

```ruby
Servus.with_context(actor: "gid://treasury/User/7", via: :api) do
  Treasury::TransferGold::Service.call_async(from_account: 1, to_account: 2, gold_dragons: 50)
end

# on the worker, inside the service:
Servus.context.actor           # => "gid://treasury/User/7"
Servus.context.attributes      # => { via: :api }   a Symbol stays a Symbol
Servus.context.causation_id    # => the id of this call
# the job's call.servus payload[:causation_id] is the call that enqueued it
```

```ruby
# config/initializers/servus.rb: for every controller action (request id as correlation id)
# and every job enqueued outside a context (job id as correlation id)
Servus.configure do |config|
  config.default_context = -> { { actor: Current.user&.to_global_id&.to_s, tenant_id: Current.tenant&.id } }
end
```

- `default_context` also runs again as an event is emitted and as a job is made, so they say who is acting at that moment. What `Servus.with_context` gave stays as given, and a `nil` value leaves the current one alone.
- A job from `call_async` or an event carries the context and runs in it again, with the enqueuing call or event as its call's cause. The context goes through ActiveJob's serializers, so Symbols, Times and records arrive as themselves.
- An event emitted outside any context has a correlation id of its own, and its reactions' calls have the event as their cause.
- A call outside any context starts a new correlation. Prefer ids or GlobalID strings to records: values travel with jobs.

## Instrumentation and logging

New: Servus sends ActiveSupport notifications, and its log lines are written from them.

```ruby
ActiveSupport::Notifications.subscribe("call.servus") do |event|
  event.payload.values_at(:service, :outcome, :code)
  # => [Treasury::TransferGold::Service, :decline, :"treasury.insufficient_funds"]
end
```

| Notification | Sent | Payload |
| --- | --- | --- |
| `call.servus` | around every call | `service`, `args`, `id`, `causation_id`, `correlation_id`, `outcome` (`:complete`/`:decline`/`:exception`), `response`, `code`, `kind`, `duration_ms`; with ActiveRecord also `db_queries`, `db_cached_queries`, `db_runtime_ms` |
| `enqueue.servus` | around every `call_async`, only while subscribed | `service`, `args`, `job` |
| `emit.servus` | around every event dispatched | the payload's own keys, `metadata` |
| `stream.servus` | when a stream's read ends | `service`, `written`, `reason` |

Log lines are in milliseconds, count database work, and name the decline's code:

```
# 1.x
Treasury::TransferGold::Service succeeded in 0.004s
Treasury::TransferGold::Service failed in 0.002s with error: Insufficient funds
Treasury::TransferGold::Service guard failed: Insufficient balance: need 50, have 10

# 2.0
Treasury::TransferGold::Service completed in 4.1ms (2 queries, 0.2ms db)
Treasury::TransferGold::Service declined in 2.1ms with reason: treasury.insufficient_funds: Only 5 gold dragons available
```

A decline made by `rescue_from` names the exception, which the reason's message does not:

```
Treasury::PostEntry::Service declined in 31.0ms with reason: treasury.ledger_unavailable: The ledger is unavailable. Try again shortly (caused by Faraday::TimeoutError: execution expired)
```

- `config.logging = false` turns Servus's lines off; the notifications are still sent.
- `Servus::Events::Bus.enable_logging!` is removed: the event line is always written (unless logging is off). Its bracketed id is now `metadata.id`.
- Durations use the monotonic clock.

## The manifest

New: `Servus.manifest` describes every loaded service, event, guard and catalog code as plain data, for scripts, tests and agents.

```ruby
Servus.manifest.keys   # => [:services, :events, :guards, :codes]

Servus.manifest[:codes][:codes].first
# => { code: :account_frozen, kind: :legal_hold, status: 451, description: nil,
#      message: "This account is frozen by court order", data: nil }
```

```bash
rails servus:manifest > servus.json                       # everything, as JSON
rails "servus:describe[Treasury::TransferGold::Service]"  # one service, event, guard or code, as YAML
rails "servus:describe[treasury.insufficient_funds]"
```

A service entry holds its schemas, `rescue_from`, `emits`, lazy resolvers and job; an event its schema, `enqueue`s and emitters. See [Manifest](/reference/manifest).

## Testing

Matchers take codes, groups or `kind:`, like `matches?`.

| 1.x | 2.0 |
| --- | --- |
| `be_service_success` | `be_completed` |
| `be_service_failure(Servus::Support::Errors::NotFoundError)` | `be_declined(kind: :not_found)` |
| `be_guard_failure("insufficient_balance")` | `be_declined(:"treasury.insufficient_funds")` |
| `servus_success_response(data)` | `servus_completed_response(data)` |
| `servus_failure_response("msg", type: NotFoundError)` | `servus_declined_response(:"treasury.account_not_found", message: "msg")` |
| `config.include Servus::Testing::ExampleBuilders` | `config.include Servus::Testing::ResponseBuilders` |
| `call_service(Payments::Charge::Service).with(order_id: 456, queue: :low_priority).async` | `call_service(Payments::Charge::Service).with(order_id: 456).async` |
| `SufficientBalanceGuard.new(account:, amount:).test` | `SufficientBalanceGuard.passes?(account:, amount:)` |

```ruby
expect(result).to be_declined(:"treasury.insufficient_funds").with_data(available: 10)
expect(result).to be_declined(:treasury)

expect { post transfers_path, params: }.to raise_service_error(kind: :not_found)     # request specs

expect { Servus.with_context(actor: "gid://treasury/User/7") { transfer } }
  .to emit_event(GoldTransferredEvent).with(transferred: 5)
  .with_metadata(hash_including(actor: "gid://treasury/User/7"))

expect { Payments::Charge::Service.set(queue: :low_priority).call_async(order_id: 456) }
  .to call_service(Payments::Charge::Service).with(order_id: 456).async   # sees set(...) too

expect { transfer }.to emit_event(:gold_transferred_event).once                 # exactly one; without it, two pass
expect { 2.times { transfer } }.to emit_event(:gold_transferred_event).exactly(2).times

sse_events(response).map(&:event)   # => ["row", "decline"]   (Servus::Testing::StreamHelpers)
sse_events(response).first.data     # => { "id" => 1, "amount" => 50 }; a String event's data is its text
```

```ruby
expect { Treasury::SettleLedger::Service.call(ledger_id: 1) }
  .to call_service(Audit::Record::Service)   # Audit::Record runs; the caller gets its response (1.x: nil)
```

- `raise_service_error` combines with `.and change { ... }`, but not with `raise_error` or a second `raise_service_error`.
- `call_service` no longer needs rspec-mocks. `require "servus/testing/rspec"` loads the RSpec helpers alone; `require "servus/testing"` still loads them.
- Fixed: `expect { ... }.not_to call_service(...)` passes when the service is not called (it always failed in 1.x).
- Fixed: an expectation that fails inside the block of `emit_event` or `call_service` fails the example (1.x swallowed it).
- Removed: `servus_arguments_example`, `servus_result_example`, `servus_failure_example` and `Servus::Testing::ExampleExtractor`.

### Minitest

The same checks, as Minitest assertions. See [Testing with Minitest](/testing/minitest).

```ruby
require "servus/testing/minitest"

class ActiveSupport::TestCase
  include Servus::Testing::Minitest
end

assert_completed result
assert_declined result, :"treasury.insufficient_funds", data: { available: 10 }

event = assert_emits_event(:gold_transferred_event) { transfer }   # returns the event
assert_emits_event(:gold_transferred_event, count: 1) { transfer } # exactly one
assert_equal "user:1", event.metadata.actor

assert_service_called(Ravens::Dispatch::Service, with: { house_id: 1 }, async: true) { post decrees_path }
refute_service_called(Audit::Record::Service) { transfer }
assert_service_error(:account_frozen) { transfer }
```

## RuboCop plugin

```yaml
# .rubocop.yml
plugins:
  - servus:
      require_path: rubocop/servus
```

```ruby
decline(:"treasury.insufficent_funds")
#        ^ Servus/KnownCode: `treasury.insufficent_funds` is not a code in the code catalog.
#          Did you mean `treasury.insufficient_funds`?

class Treasury::Open::Service < ApplicationService
  def initialize(house:) = @house = house
  # ^ Servus/NoInitialize: Declare arguments in `schema arguments:`. Servus builds `initialize` from it.
end
```

`Servus/UncheckedResponse` (off by default) flags `Service.call(...).data` read without checking `completed?`. See [RuboCop Plugin](/rails/rubocop).

## Generators

Generated code follows 2.0: the arguments schema is the declaration, and classes nest one module per namespace.

```bash
rails g servus:install                                                           # new
rails g servus:service treasury/transfer_gold from_account gold_dragons:integer
rails g servus:guard treasury/sufficient_balance account amount:integer
rails g servus:event treasury/gold_transferred
```

```ruby
# 1.x: servus:service
module Treasury::TransferGold
  class Service < Servus::Base
    schema(arguments: { ... properties: { from_account: {}, gold_dragons: {} } })
    def initialize(from_account:, gold_dragons:) ...
    attr_reader :from_account, :gold_dragons
  end
end

# 2.0: servus:service
module Treasury
  module TransferGold
    class Service < Servus::Base
      schema(arguments: { ... properties: { from_account: {}, gold_dragons: { type: 'integer' } } })
      def call ...
    end
  end
end
```

- Specs mirror the source directory without `app/`: `spec/events`, `spec/guards` (1.x: `spec/app/events`, `spec/app/guards`); `servus:service` follows `config.services_dir`.
- `servus:event` and `servus:guard` keep the namespace in the path: `app/events/treasury/gold_transferred_event.rb`.
- `servus:guard` takes `name[:type]` parameters, writes an empty `verify`, a spec that calls `passes?`, and a placeholder code grouped by namespace (`treasury.sufficient_balance`).
- Fixed: `name:type` parameters (1.x wrote invalid Ruby), doubled suffixes (`GoldTransferredEventEvent`), missing final newlines, spec helpers that did not exist, and `--no-docs` on guards.

## Rails loading

- The code catalog loads at boot and reloads in development when a catalog file changes.
- `require 'servus'` no longer loads the controller helpers; the Railtie does.
- Guards are autoloaded, not required from `config.guards_dir`.
- Fixed: Event classes register again on every reload. In 1.x the console's `reload!` left the event bus empty.

## Upgrading

Work through [Upgrading to 2.0](/getting-started/upgrading): it orders every breaking change above, with search terms for each call site. The full list is in the [changelog](https://github.com/zarpay/servus/blob/main/CHANGELOG.md).

## Removed

| Removed | Use instead |
| --- | --- |
| `success(data)` | `complete(data)` |
| `failure(message, type:)`, `failure!` | `decline(:"code", data:, message:)` |
| `success?`, `failure?`, `result.error` | `completed?`, `declined?`, `result.reason` |
| `error!(message, type:)` | `error!(:"code")`, raising `Servus::Error` |
| `Servus::Support::Errors::*` (`ServiceError`, `NotFoundError`, `GuardError`, ...) | catalog entries and kinds |
| `error.http_status`, `error.api_error` | `catalog.kinds.status(reason.kind)`, `reason.to_h` |
| `Servus::Support::Response` | `Servus::Response` |
| Handwritten `initialize` / `attr_reader` | `arguments` schema |
| `Base.before_call`, `.after_call`, `.benchmark` | `Servus::Call` (internal) |
| `Base::Logger`, `Base::Emitter`, `Base::Validator` | `logger`, or the full constant |
| Guard DSL (`http_status`, `error_code`, `message`, `kwargs`, `test`) | `schema arguments:` and `verify` |
| `enforce_<name>!`, `check_<name>?`, `Servus::Guards` | `SomeGuard.enforce!`, `SomeGuard.passes?` |
| `PresenceGuard`, `TruthyGuard`, `FalseyGuard`, `StateGuard` | `decline` with your own code |
| `Servus::Support::MessageResolver` | catalog `message` and I18n |
| `run_service`, `render_service_error`, `Servus::Helpers::ControllerHelpers` | `call_service`, `Servus::Controller` |
| `arguments_schema`, `result_schema`, `failure_schema`, `payload_schema`, `Servus::Schema.ref` | `schema_for(:type)` (`:decline` for the failure schema), `{ "$ref" => ... }` |
| `Validator.load_schema`, `.cache`, `.clear_cache!` | — |
| `call_async(queue:, wait:, ...)`, `job_options:` | `set(...).call_async(...)` |
| `async queue:, priority:` | `async do queue_as ...; queue_with_priority ... end` |
| `Servus::Events::Bus.emit` (public) | `emits`, `SomeEvent.emit` |
| `Bus.enable_logging!` | always on; `config.logging` |
| `subscribe_all` keywords `started_at:`, `finished_at:`, `id:` | `metadata.occurred_at`, `metadata.id` |
| `Event.invoke`, `enqueue(async:)` shim | — |
| `emits ..., on: :success` / `on: :failure` | `on: :complete` / `on: :decline` |
| `be_service_success`, `be_service_failure` | `be_completed`, `be_declined` |
| `be_guard_failure` | `be_declined(:"code")` |
| `servus_success_response`, `servus_failure_response` | `servus_completed_response`, `servus_declined_response` |
| `servus_*_example` fixtures, `ExampleExtractor` | build arguments in the spec |
| `Servus::Testing::ExampleBuilders` | `Servus::Testing::ResponseBuilders` |
| `config.schema_validator`, `json-schema` | `json_schemer` |
| `config.lockdown_enabled` | always on |
| `config.require_service_arguments_schema` | — |
| `config.include_default_guards` | — |
| `config.event_payload_enricher` | `Servus.with_context`, `config.default_context` |
| `sig/` RBS stub | — |
