## [2.0.1] - 2026-12-13

Fixed:

- An `enqueue` with no block works again for an event with the default
  `on: :complete` payload. 2.0.0 raised
  `Servus::Events::Errors::InvalidArgumentsError` for it, because the payload
  is the call's data, which wraps a Hash and is not one.

## [2.0.0] - 2026-12-13

[Upgrading to 2.0](https://zarpay.github.io/servus/getting-started/upgrading)
walks through the breaking changes in the order to make them.

A service now completes or declines. A decline is a value with a code and a
kind, declared in a YAML catalog, where 1.x's failure used an exception class
that carried an HTTP status. "Error" means only an exception, raised by
`error!`. Controllers say what each outcome renders; Servus no longer renders
anything.

### Complete and decline

Breaking:

- A service's two outcomes are renamed, so that an ordinary outcome no longer
  reads as something that broke. From 1.4.1's names:
  - `success(data)` is `complete(data)`, and `failure(...)` and `failure!(...)`
    are `decline(:"code", message:, data:)`.
  - `result.success?` and `result.failure?` are `result.completed?` and
    `result.declined?`.
  - `result.error` is `result.reason`, a `Servus::Reason` value in place of a
    `Servus::Support::Errors::ServiceError`.
  - The `Servus::Support::Errors` classes are gone. A decline names a code from
    the code catalog, and `error!` raises `Servus::Error`, one subclass per
    kind, such as `Servus::Error::NotFound`.
  - `emits ..., on: :success` and `on: :failure` are `on: :complete` and
    `on: :decline`. `on: :error!` is unchanged.
  - `be_service_success` and `be_service_failure` are `be_completed` and
    `be_declined`; `servus_success_response` and `servus_failure_response` are
    `servus_completed_response` and `servus_declined_response`.
  - `schema failure:` is `schema decline:`.
  - Log lines read `completed in ...` and `declined in ... with reason: ...`,
    where they read `succeeded in ...` and `failed in ... with error: ...`.
### Requirements

Breaking:

- Ruby 3.3 or later is required.
- ActiveSupport 8.1 or later is required. 1.x allowed 8.0.
- `json_schemer` is the only schema validator and is now a dependency.
  `json-schema` and `config.schema_validator` are removed.
- The `sig/` RBS stub is removed.

### Services and responses

Breaking:

- `decline` takes the full code of a catalog entry, not a message and an
  error class: `decline(:"treasury.insufficient_funds", data: { available: 10 })`.
  `message:` overrides the entry's message for that decline.
- `decline` ends the service wherever it is called: in `call`, in a method it
  calls, inside a `stream` block or in a `rescue_from` block. It is a `throw`,
  as `failure!` was. `failure!` is removed.
- `error!` takes a code, as `decline` does, and an optional `message:`, and
  raises `Servus::Error`, which carries the declined `response` and its
  `reason`, in place of the error class itself. It takes no `data:`: an error is
  an exception, carries no data, and no schema checks it.
- Decline data lives on the reason: `result.reason.data` holds it and
  `result.data` is `nil` for a declined response.
- `Servus::Support::Response` is now `Servus::Response`, built with
  `Response.new(data:)` or `Response.new(reason:)` in place of the positional
  `Response.new(success, data, error)`.
- `Servus::Base.before_call`, `.after_call` and `.benchmark` are removed. The
  steps of a call live in `Servus::Call`.
- Lockdown is always on and `config.lockdown_enabled` is removed: `.new` and
  the instance `#call` are private, and `Service.call` is the only way to run a
  service.
- `complete`, `decline`, `error!`, `stream` and `logger` are private on a
  service instance. They are for the service's own code.
- `Servus::Base::Logger`, `Base::Emitter` and `Base::Validator` are removed.
  Inside a service they hid Ruby's own names, so a bare `Logger` meant Servus's
  logger. Use `logger` (the service's logger) or the full constant name.
- A service's arguments come from its `arguments` schema, and nowhere else.
  Servus gives every service one `initialize`, which sets an instance variable
  for each property of the schema: the value passed, else the property's
  `default`, else `nil`. A Hash default arrives with Symbol keys, as a caller
  would pass it. A computed default, such as `Time.current`, goes in
  `call`. A service without an `arguments` schema takes no arguments.
- A service that writes its own `initialize`, or gets one from a module such
  as `Dry::Initializer`, raises `Servus::InitializerDefinedError` the first
  time it is called.
- An argument the schema does not list raises `ArgumentError`
  (`unknown keyword: :x`).
- Each argument has a private reader, so `call` reads `gold_dragons` in place
  of `@gold_dragons` and needs no `attr_reader`. A property whose name is not
  a valid Ruby name, or that would replace a public `Object` method such as
  `hash` or `class`, or a Servus method such as `decline` or `logger`, raises
  `ArgumentError` the first time the service is called.
- `config.require_service_arguments_schema` is removed: a service either has
  an arguments schema or takes no arguments.

### Codes and the catalog

Breaking:

- The `Servus::Support::Errors` hierarchy is removed: `ServiceError`,
  `NotFoundError`, `GuardError` and every other HTTP-named class.
  `error.http_status` and `error.api_error` are gone; the status belongs to
  the kind (`Servus::Codes.catalog.kinds.status(reason.kind)`), and
  `reason.to_h` is `{ code:, kind:, message:, data: }`.
- Anything but the full code of a catalog entry, a 1.x message String or a
  kind included, raises `Servus::Codes::UnknownCodeError`, naming the nearest
  codes the catalog has.
- The validation exceptions moved out of `Servus::Support::Errors`:
  `Servus::ValidationError` and `Servus::SchemaRequiredError`.

Added:

- The code catalog, the YAML files under `config/servus/codes/`: `kinds:` to
  add a kind or change a status, and `codes:` holding entries, flat or nested
  in groups. An entry's code is the dotted path to it. An entry has a `kind`
  and may have a `message` (a String in the default language, interpolated
  with the decline's data), a `description` for the team and a `data` schema
  the decline's data is validated against.
- A catalog that cannot be used as written raises
  `Servus::Codes::InvalidCatalogError` naming the file and the code: an entry
  without a kind, an empty entry or group, a key an entry does not take, a kind
  that is not a name, a message that is not a String, two entries with one
  code (`DuplicateCodeError`) or a kind no file defines (`UnknownKindError`).
- Default kinds for the common HTTP statuses, from `bad_request` (400) to
  `gateway_timeout` (504), including `not_found`, `conflict`, `unprocessable`,
  `rate_limited`, `internal` and `unavailable`.
- Translations from I18n under `servus.codes.<code>`, resolved in the
  reader's locale when the message is read.
- `reason.matches?` takes a full code or a group, or `kind:` as a keyword. A
  name that is neither a code nor a group raises `UnknownCodeError`.
- `reason.cause`.
- `Servus::Codes.build(code, message:, data:)` builds the reason a decline
  would carry.
- `config.codes_path` (a path or a glob, relative to `config.root`; the
  default is `config/servus/codes/**/*.yml`) and `config.root`.
- One `Servus::Error` subclass per kind, such as `Servus::Error::NotFound`,
  with `error.status` and `error.reason`.

### `rescue_from`

Breaking:

- `use:` takes a code, and `decline` in a block takes one too. The decline's
  message comes from the catalog and no longer embeds the exception's class
  and text; the exception is kept as `reason.cause`.
- `rescue_from` without a block requires `use:`. 1.x used `ServiceError`.
- A block's response is what it returns, or the `decline` it calls. 1.x took
  the last `success` or `failure` called.
- A response from `rescue_from` is validated, logged and emits events like any
  other. 1.x returned it unchecked, logged the exception as uncaught and
  emitted no events.
- `rescue_from` covers what the service's `call` raises, and nothing else.
  Invalid arguments, an exception from `initialize` and a response that breaks
  its schema raise to the caller, where 1.x let a `rescue_from` for
  `ValidationError` or `StandardError` turn them into a failure response.
- `rescue_from` never rescues Servus's own exceptions, even
  `rescue_from StandardError`: `Servus::Error`, from `error!`, and
  `Servus::ValidationError`, from invalid arguments, results and stream
  values. A called service's are not rescued either. 1.x turned them into
  failures. The list is `Servus::Support::Rescuer::NEVER_RESCUED`.
- The last declaration that covers an exception wins, as in Rails, so a
  subclass's declaration wins over its parent's. 1.x used the first.

Changed:

- `decline` inside a `rescue_from` block accepts `data:` and `message:`.

### Guards

Breaking:

- A guard is a class with a `schema arguments:` and a `verify`, which returns
  when the guard passes and calls `decline(code, message:, data:)` with the
  full code of a catalog entry when it does not. Its arguments follow a
  service's rules: each property of the schema gets an instance variable and
  a private reader, an argument the schema does not list raises
  `ArgumentError`, and a guard that writes `initialize` raises
  `Servus::InitializerDefinedError`. The DSL is removed: `http_status`,
  `error_code`, `message` (with `Servus::Support::MessageResolver`), `kwargs`
  and the readers it made for each argument, `test` and the instance methods
  `message` and `error`.
- `enforce!` and `passes?` validate the arguments against the guard's schema
  before it runs, and raise `Servus::InvalidArgumentsError` when they break
  it. `Guard.new` is private: a guard runs only through `enforce!` and
  `passes?`.
- Services call a guard by name, `SomeGuard.enforce!(...)` and
  `SomeGuard.passes?(...)`. The generated `enforce_<name>!` and
  `check_<name>?` methods are removed, with the `Servus::Guards` module that
  held them.
- The built-in guards are removed: `PresenceGuard`, `TruthyGuard`,
  `FalseyGuard` and `StateGuard`, with `enforce_presence!`, `enforce_truthy!`,
  `enforce_falsey!`, `enforce_state!` and their `check_` versions. Write each
  check as a `decline` with a code of your own.
- `config.include_default_guards` is removed.
- The Railtie no longer requires the files under `config.guards_dir`. Rails
  autoloads guards like any other class, and `config.guards_dir` is only
  where `rails g servus:guard` writes them.
- A guard's decline is an ordinary declined response: `GuardError` and the
  `:guard_failure` throw are gone, and nothing marks a decline as a guard's.
  The `guard failed:` log line is gone; a guard's decline is logged as any
  decline is.

Added:

- `SomeGuard.enforce!(...)` ends the running service with the guard's
  decline wherever it is called: in `call`, in a method it calls, inside a
  `stream` block or in a `rescue_from` block. Outside a service it raises
  `Servus::Error`.
- `SomeGuard.passes?(...)` runs the same `verify` and returns `true` or
  `false`, anywhere.
- A guard's decline data is validated against its catalog entry's `data`
  schema when a service, or its stream, ends with the guard's decline, as a
  service's own is. `enforce!` outside a service raises with the data
  unchecked.
- A guard enforced in a `rescue_from` block keeps the rescued exception as
  its reason's `cause`, as `decline` there does.
- `rails g servus:guard` suggests a placeholder code grouped by the guard's
  namespace.

### Schemas and validation

Breaking:

- A `pattern` is read as ECMAScript, so `^...$` covers the whole value, and
  `ValidationError` messages use `json_schemer`'s wording.
- `Servus::Support::Validator` is now `Servus::Schema::Validator`, and its
  `load_schema`, `cache` and `clear_cache!` are removed.
- `schema_for(:arguments)` and its siblings are the only schema readers.
  `arguments_schema`, `result_schema`, `failure_schema`, `payload_schema` and
  `Servus::Schema.ref` are removed; `failure_schema` is
  `schema_for(:decline)`, and a reference is written as
  `{ "$ref" => "#/key/path" }`.
- A `failure` schema is a `decline` schema. It describes the reason, checked
  as `{ code:, kind:, data: }`, where 1.x checked the failure's data alone:
  rules for the data move under `properties.data`. It checks every decline,
  where 1.x skipped a failure without data, so a data rule such as `required`
  now applies to declines whose `data` is `null` too; use `if` and `then` on
  the code to limit it. A `code` enum lists the codes a service can decline with, and a
  decline with any other code raises `Servus::InvalidResultError`:
  `Invalid decline <code> from <Service>`.

Added:

- A failed schema check raises a subclass of `Servus::ValidationError` that
  names the check: `InvalidArgumentsError`, `InvalidResultError`,
  `InvalidStreamError` or `InvalidEventError`. `rescue Servus::ValidationError`
  still catches them all.
- A decline's data is validated against its catalog entry's `data` schema,
  raising `InvalidResultError`.

Changed:

- Schemas are read as JSON Schema draft-07, so `if`, `then` and `else` work.
  What draft-07 added that could refuse a value draft-06 accepted is left
  unchecked: the `date`, `time`, `iri` and other new formats, and
  `contentEncoding` and `contentMediaType`, which stay annotations.
- A response is validated before its outcome is logged, so a response that
  breaks its schema is logged once, as a validation error.

### Controllers

Breaking:

- `run_service` and `render_service_error` are removed, with
  `Servus::Helpers::ControllerHelpers`. The Railtie includes `Servus::Controller`
  in every controller. Use `call_service` with a block:
  `on.complete { |data| ... }` and `on.decline(:"code") { |reason| ... }`.
- A decline the action has no handler for raises `Servus::Error`, where 1.x
  rendered JSON. To keep one JSON shape for every decline, rescue
  `Servus::Error` in a base controller and render `error.reason.to_h` with
  `error.status`.
- A handler that renders or redirects ends the action: code after
  `call_service` does not run. `after_action` callbacks still do.

Added:

- `call_service` returns the data of a completed call, or the value of the
  handler that ran, and sets `@result`, so one action can call several
  services in order. Without a block it returns the data of a completed call
  and raises for a decline.
- `on.decline` takes full codes, groups or `kind:`, tried in the order the
  handlers are written. With no name it matches every decline. A name that is
  neither a code nor a group raises when the handler is declared, before the
  service runs. A handler that does not render makes the step optional.
- A decline handler whose `respond_to` has no branch for the request's format
  raises the decline as `Servus::Error`.
- A `call_service` handler may render in a `before_action`. The render stops
  the callback chain, as any render there does, and `call_service` returns
  the handler's value.
- Rails is told the status of each `Servus::Error` subclass, so an unhandled
  decline gets the right error page. `Servus::InvalidArgumentsError` is
  answered with a 422, where 1.x's `ValidationError` was a 500.

### Streaming

Added:

- `stream { |out| out << value }` in a service completes with data that is a
  `Servus::Stream`. The block runs when the stream is read.
- `decline`, a guard's `enforce!`, or an exception the service declares with
  `rescue_from` ends a stream with a decline, found afterwards on
  `stream.reason`. A `rescue_from` block that returns a `complete` cannot end a
  stream, so the exception is raised to the reader.
- An exception raised by the code reading the stream reaches the reader as
  itself. It leaves the service's block as an exception, so a transaction
  around the writes rolls back.
- The block runs in the context of the call that returned the stream, however
  late it is read: a `stream_body` read after the action has returned keeps
  the request's actor, attributes and correlation id, with that call as its
  cause.
- A `stream` schema for the values of a stream, raising
  `Servus::InvalidStreamError`. The first value is checked by default;
  `stream_validation :all`, `:first` or `:off` on a service changes that, and
  `config.stream_validation` sets the default. Both raise `ArgumentError` for
  any other value.
- `stream_body` in controllers sends a stream as the response body, written by
  a block. `stream_sse` sends it as server-sent events: a String as it is, any
  other value as JSON. It ends a stream that declined with a `decline` event,
  carrying the reason; the name does not clash with EventSource's own `error`
  event. An exception the service does not declare ends the events with no
  `decline` event.
- A log line and a `stream.servus` notification, with the `written` count and
  the `reason`, when a read ends. A read
  stopped by the reader's own exception writes no log line, and
  `stream.servus` carries that exception as its `exception_object`.

### Async jobs

Breaking:

- `call_async` takes only the service's arguments, so a service may have an
  argument called `queue`, `wait`, `wait_until` or `priority`. Scheduling for
  one call goes through `Service.set(queue:, wait:, wait_until:,
  priority:).call_async(**args)`, as with ActiveJob's `set(...).perform_later`;
  `set` raises `ArgumentError` for any other option. A scheduling option left
  in `call_async` is passed to the service as an argument.
- `Servus::Events::Errors::AnonymousServiceError` is now
  `Servus::Extensions::Async::Errors::AnonymousServiceError`. `call_async`
  raises it, so it sits with the other async errors.
- `job_options:` is removed, from `call_async`, from `enqueue` and from a
  router's `Invocation` options.
- `async` takes only a block, evaluated in the job class, for the service's
  defaults: `async do queue_as :critical; queue_with_priority 5 end`. The
  `queue:` and `priority:` keywords are removed, and `async` without a block
  raises `ArgumentError`.
- `call_async` raises `JobEnqueueError` only for `ActiveJob::EnqueueError` and
  `ActiveJob::SerializationError`. Under the `:inline` adapter an exception
  the service raises reaches the caller as itself, where 1.x wrapped it as
  `JobEnqueueError`.

Fixed:

- The Railtie loads `ActiveJob::Base` after the application's initializers,
  so `async` in a service's class body works in development without a
  `require` in the application.
- The error classes of the async and lazy-resolver extensions load with
  `require 'servus'`. A `rescue_from` naming one in a base service raised
  `NameError` when it was read before ActiveRecord or ActiveJob had loaded.

### Events

Breaking:

- `Servus::Events::Bus.emit` is private. Emit through `emits` on a service or
  `SomeEvent.emit(payload)`, which validate the payload.
- The emitter's helpers on a service instance (`emit_events_for`,
  `emission_condition_met?`, `evaluate_emission_condition`,
  `build_event_payload`, `validate_event_payload!`) are private. They were
  marked `@api private` in 1.x; Servus calls them itself.
- `config.event_payload_enricher` is removed. What it added to every payload
  is the event's metadata, kept beside the payload; set the actor and your own
  attributes with `Servus.with_context`.
- `Bus.subscribe_all` yields `|event_name, payload, metadata|`. The
  `started_at:`, `finished_at:` and `id:` keywords are removed; read
  `metadata.occurred_at` and `metadata.id`.
- The `servus.events.<name>` notification adds a `metadata` key beside the
  payload's own keys, so a payload may not use the key `metadata`; emitting
  one raises `ArgumentError`.
- The default `on: :decline` and `on: :error!` payload is `result.reason`, a
  `Servus::Reason` in place of an exception.
- `enqueue` raises `ArgumentError`, when the Event class loads, for any option
  other than `queue:`, `wait:`, `wait_until:`, `priority:`, `if:` and
  `unless:`.
- A router's `resolve` takes the event's metadata as a third argument:
  `resolve(event_name, payload, metadata)`.
- A router's `Servus::Events::Invocation` raises `ArgumentError` for an option
  other than `queue:`, `wait:`, `wait_until:` and `priority:`, where it
  dropped it.
- The 1.0 shims are removed: `Event.invoke`, and the explanatory error for
  `enqueue(async:)`.

Added:

- Event metadata, `Servus::Events::Metadata`, beside every payload: `id`,
  `name`, `occurred_at`, `correlation_id`, `causation_id`, `actor`,
  `attributes` and `service`. Subscribers get it, and so does what decides
  an event's reactions: an `enqueue` block and its `if:` and `unless:`
  conditions take it as a second argument, `|payload, metadata|`, when they
  name one. The payload schema does not see it.
- `Bus.registered_events` lists every registered Event class.
- `Servus::Events::Errors::InvalidArgumentsError`, raised when the arguments
  for an enqueued service are not a Hash. A decline's default payload is a
  `Servus::Reason`, so an `enqueue` for one needs a block.

Changed:

- A `subscribe_all` subscriber that raises no longer reaches the code that
  emitted the event. Its error is reported through ActiveSupport's error
  reporter (`Rails.error`), and the other subscribers still run.

### Testing

Breaking:

- `be_declined` (1.x: `be_service_failure`) takes a full code or a group, or
  `kind:` as a keyword, in place of an error class.
- `be_guard_failure` is removed. Use `be_declined(:"code")`.
- The schema example fixtures are removed: `servus_arguments_example`,
  `servus_result_example`, `servus_failure_example` and
  `Servus::Testing::ExampleExtractor`.
- `Servus::Testing::ExampleBuilders` is now `Servus::Testing::ResponseBuilders`,
  with `servus_completed_response(data)` and
  `servus_declined_response(code, message:, data:)`.
- `call_service(...)` without `.async` runs the service and records the
  call, so the caller gets the real response. 1.x stubbed `.call` to return
  `nil`.
- The `call_service(...).async` matcher's `.with` names the service's
  arguments only. The matcher sees `call_async` and `set(...).call_async`
  alike.

Added:

- `Servus::Testing::Minitest`, loaded with `require "servus/testing/minitest"`:
  `assert_completed`, `assert_declined`, `assert_emits_event`,
  `refute_emits_event`, `assert_service_called`, `refute_service_called`,
  `assert_service_error` and `assert_schema`, plus the response builders and
  stream helpers. They run the same checks as the RSpec matchers. Expected
  data, payloads and arguments compare with `==`; the block assertions return
  the event, call arguments or error to assert on further.
- `require "servus/testing/rspec"` loads the RSpec helpers alone.
  `require "servus/testing"` still loads them, as in 1.x.
- `call_service` no longer needs rspec-mocks.
- `be_declined(...).with_data(...)`.
- `emit_event(...).with_metadata(...)` matches the event's metadata as a hash.
  With `.with`, one emitted event must match both.
- The `raise_service_error` matcher, for request specs. It takes a full code
  or a group, or `kind:`, as `be_declined` does. It combines with
  `.and change { ... }`, but not with `raise_error` or a second
  `raise_service_error`.
- `Servus::Testing::StreamHelpers`: `sse_events`. Each event's data is parsed
  from JSON when it is JSON, else kept as the text sent, its `data:` lines
  joined by newlines.
- `emit_event(...).once` and `.exactly(n).times`, and
  `assert_emits_event(..., count: n)` in Minitest, pass only when exactly that
  many matching events are emitted. Without them, an event emitted twice
  passes as well as one emitted once.

Fixed:

- `expect { ... }.not_to call_service(...)` passes when the service is not
  called, and the matcher's failure messages name the calls it saw. In 1.x the
  negated matcher always failed.
- An expectation that fails inside the block of `emit_event` or
  `call_service` fails the example, also under `not_to`. 1.x swallowed it, so
  `expect { expect(x).to eq(y) }.not_to emit_event(:e)` passed whatever `x`
  was.

### Generators

Breaking:

- `servus:event` and `servus:guard` write specs to `spec/events` and
  `spec/guards`, in place of `spec/app/events` and `spec/app/guards`. Every
  generator's spec path mirrors its source directory without the leading
  `app/`, so `servus:service` now follows `config.services_dir` too.
- `servus:event` and `servus:guard` keep a namespace in the file path:
  `treasury/gold_transferred` generates
  `app/events/treasury/gold_transferred_event.rb`.
- Generated classes are nested in a module for each part of their namespace
  (`module Treasury` / `module TransferGold`), in place of the compact
  `module Treasury::TransferGold`.
- `servus:guard` writes a guard with an empty `verify`, and a spec that calls
  `passes?`.
- `servus:service` writes no `initialize` or `attr_reader`: the arguments
  schema it writes is the declaration. `servus:guard` takes `name[:type]`
  parameters, as `servus:service` does, and writes them into the guard's
  `schema arguments:`.

Added:

- `rails g servus:install` writes a starter `config/servus/codes/codes.yml`
  and `config/initializers/servus.rb`.

Fixed:

- `servus:service` takes `name:type` parameters and writes the type into the
  arguments schema. 1.x generated invalid Ruby for them.
- `servus:event` and `servus:guard` repeated a suffix the name already had
  (`GoldTransferredEvent` became `GoldTransferredEventEvent`).
- Generated files end with a newline.
- The generated service spec named helpers that do not exist
  (`Servus::ServiceJob`, `servus_expect_event`), and the generated event spec
  named the event without its `_event` suffix.
- `--no-docs` leaves out the comments in a generated guard.

### Context

Added:

- `Servus.with_context(actor:, correlation_id:, **attributes) { ... }` sets who
  is acting, and your own attributes, for every service the block calls, every
  event they emit and every job they enqueue. Everything in the block shares
  one correlation id: the one given, the one around it, or a new one.
- `Servus.context` returns the current `Servus::Context`: `correlation_id`,
  `causation_id`, `actor` and `attributes`. `causation_id` is the id of what
  is running now: the service call, or the call or event that enqueued the
  job. A call made outside any context starts a new correlation.
- A job enqueued with `call_async` or by an event carries the context, and
  runs its service in it again, with the call or event that enqueued it as its
  call's `causation_id`. The context is serialized as ActiveJob serializes
  arguments, so a Symbol, a Time or a record in it arrives as itself on a
  real queue.
- An event emitted outside any context has its own correlation id, and the
  jobs it enqueues carry it, with the event as their calls' `causation_id`.
- `config.default_context`, a lambda that returns the Hash for
  `Servus.with_context` (`actor`, an optional `correlation_id`, and any other
  keys as attributes) for work that carried no context. It runs around each
  controller action, after the `before_action` callbacks, with the request id
  as the correlation id, and around a Servus job enqueued outside any context,
  with the job id. Unset by default.
  It runs again as an event is emitted and as a Servus job is made, laid
  over the current context, so an event's metadata and the context a job
  carries say who is acting then. What `Servus.with_context` gave stays as
  given, and a `nil` value leaves the current one as it is.

### RuboCop plugin

Added:

- A RuboCop plugin, shipped in the gem and loaded by RuboCop only:

  ```yaml
  plugins:
    - servus:
        require_path: rubocop/servus
  ```

  - `Servus/KnownCode`: every code named in `decline`, `error!`,
    `rescue_from ... use:`, a controller's `on.decline` and the
    `be_declined`, `raise_service_error` and `servus_declined_response`
    helpers is in the catalog files at `CatalogPaths`, with a suggestion for a
    misspelling.
  - `Servus/NoInitialize`: a service or guard has no `initialize` of its own.
  - `Servus/UncheckedResponse` (off by default): `Service.call(...).data`
    read without checking `completed?`.

### Manifest

Added:

- `Servus.manifest` describes the loaded services, events, guards and code
  catalog as plain data: a service's schemas, `rescue_from`, `emits`, lazy
  resolvers and job; an event's schema, `enqueue` declarations and
  the services that emit it; every catalog code with its kind and status. A
  job on ActiveJob's default queue shows that queue's name, `"default"`.
- `rails servus:manifest` prints it as JSON, and
  `rails "servus:describe[Name]"` prints one service, event, guard or code as
  YAML. Both eager load the application first.

### Instrumentation and logging

Breaking:

- `Servus::Events::Bus.enable_logging!` is removed. The event log line is
  always written, unless `config.logging` is off.
- The bracketed id in an event log line is the event's id, `metadata.id`,
  where it was the notification id.

Added:

- Servus sends ActiveSupport notifications, so a subscriber can trace, log or
  measure services. `enqueue.servus` does no work until something subscribes
  to it.
  - `call.servus` around every service call, always sent. Its payload carries
    the `service`, the filtered `args`, its `id`, its `causation_id` (the call
    it was made in, or the call or event that enqueued its job),
    `correlation_id`, an `outcome` (`:complete`, `:decline`
    or `:exception`), the `response`, the decline's `code` and `kind`, and
    `duration_ms`. For an `:exception` outcome, `response`, `code` and `kind`
    are not set. With ActiveRecord, it also carries `db_queries`,
    `db_cached_queries` and `db_runtime_ms`, nested calls included.
  - `enqueue.servus` around every `call_async`, with the `service`, the
    filtered `args` and the `job`.
  - `emit.servus` around every event dispatched, with the payload's own keys
    and the event's `metadata`. An event dispatched during a service call is sent inside that
    call's `call.servus`.

  ```ruby
  ActiveSupport::Notifications.subscribe('call.servus') do |event|
    event.payload.values_at(:service, :outcome) # => [Treasury::TransferGold::Service, :complete]
  end
  ```

  See [Instrumentation](https://zarpay.github.io/servus/features/instrumentation).
- `config.logging = false` turns off Servus's log lines, for an application
  that logs from the notifications itself. The notifications are still sent.
- The log line of a decline made by `rescue_from` names the exception:
  `declined in 31.0ms with reason: ledger.unavailable: ... (caused by
  Faraday::TimeoutError: execution expired)`. The reason reads the catalog's
  message, so the exception's own text was in no other log line.

Changed:

- Servus's log lines are written by a subscriber to `call.servus`,
  `stream.servus` and `emit.servus`. A call left by a `throw` from outside
  Servus, such as Warden's, writes no finishing line.
- The decline log line names the reason as `<code>: <message>`, where 1.x
  logged the message alone.
- A call's duration is logged in milliseconds (`completed in 12.4ms`), where
  1.x logged seconds (`succeeded in 0.012s`), which showed fast calls as
  `0.0s`.
- A call that ran database queries logs how many and how long they took:
  `completed in 12.4ms (5 queries, 1.8ms db)`.
- Service durations are measured on the monotonic clock.

### Loading and Rails

Changed:

- `require 'servus'` no longer loads the controller helpers. The Railtie loads
  them.
- In Rails the code catalog is loaded at boot and reloaded in development
  when a catalog file changes.

Fixed:

- Event classes register again on every reload, in any environment that
  reloads, and registering is safe to repeat. In 1.x the console's `reload!`
  left the event bus empty, and an environment other than development that
  reloads raised "Event ... is already registered".

## [1.4.1] - 2026-11-21

### Fixed

`schema_validator = :json_schemer` now validates what `:json_schema` accepts,
patterns aside:

- Symbols in a schema read as strings. `required: %i[name]` refused every
  call, since serialized data carries the key `"name"`.
- `format: "uri"` takes any reference `json-schema` parses, `/path` included,
  rather than only an absolute URI.

## [1.4.0] - 2026-11-21

`schema_validator` chooses the gem that validates schemas. `:json_schemer`
reads each `pattern` as ECMAScript, as JSON Schema defines it, so `^...$`
covers the whole value; the default, `:json_schema`, reads it as Ruby, where
`^[0-9]+$` accepts `"123\nanything"`.

```ruby
Servus.configure do |config|
  config.schema_validator = :json_schemer # add json_schemer to your Gemfile
end
```

Both validate as draft-06 and check the same formats. Under `:json_schemer` a
pattern must be valid ECMAScript (`^`, `$`, never `\A`, `\z`), and
`ValidationError` messages are worded differently. The default is unchanged.

See [Schema Validation](https://zarpay.github.io/servus/features/schema-validation#choosing-the-validator).

`lazily` takes an `optional:` keyword, so a service can accept an optional
record or id without dropping `lazily`.

```ruby
lazily :referrer, finds: User, optional: true
```

With `optional: true`, `nil` (including an input that isn't passed and defaults
to `nil`) and an id (or `by:` value) that finds no record resolve to `nil`
instead of raising; an array of ids resolves to the records that were found.
Without it, behaviour is unchanged.

See [Lazy Resolvers](https://zarpay.github.io/servus/features/lazy-resolvers#optional-records).

## [1.3.1] - 2026-11-04

`event_payload_enricher` adds the same thing to every event payload, so what
every event should say alike — who caused it, the tenant, when — is configured
once rather than built by each service.

```ruby
Servus.configure do |config|
  config.event_payload_enricher = lambda do |payload, event_name:, service:|
    payload.merge(meta: { actor: Current.user&.id })
  end
end
```

It is given each payload as built, the event's name and the emitting service
(`nil` from `Event.emit`), and applied on both emission paths before
validation, so an Event's schema may require what it adds.

See [Event Bus](https://zarpay.github.io/servus/features/event-bus#adding-the-same-metadata-to-every-event).

## [1.3.0] - 2026-11-02

A service's job now subclasses its parent service's job, so `async` on a base
service configures every service beneath it, and a service's own `async`
overrides what it inherits.

```ruby
class ApplicationService < Servus::Base
  async queue: :within_10_minutes
end

class Reports::Rebuild::Service < ApplicationService; end
# Reports::Rebuild::ServiceJob runs on :within_10_minutes
```

A service that nothing configures now runs on ActiveJob's configured default
queue (`config.active_job.default_queue_name`). Servus's job class named
`:default` itself, which hid an application's own default from every service.

Two things change for an existing application:

- `async` settings on a base service, which used to configure only that
  service's job, now reach every subclass that does not override them.
- An application that changed `default_queue_name` will see services it never
  configured move from `:default` to that queue. Its workers must read it.

See [Async Execution](https://zarpay.github.io/servus/features/async-execution).

## [1.2.0] - 2026-10-22

`failure!` ends a service with a failure from anywhere inside `call`, so a check
can live in its own method instead of being returned from `call`.

```ruby
def call
  account_open!
  success(account.withdraw!(amount))
end

private

def account_open!
  return if account.open?

  failure!("Account is closed", type: UnprocessableEntityError)
end
```

It takes the same arguments as `failure` and produces the same response, which
is logged, validated, and emits events the same way. It is a `throw`, not an
exception, so `rescue` and `rescue_from` do not see it. Leaving an ActiveRecord
transaction with it commits the transaction.

See [Error Handling](https://zarpay.github.io/servus/features/error-handling).

## [1.1.0] - 2026-09-07

Servus's logger is now configurable, and a service class can carry its own.

```ruby
Servus.configure do |config|
  config.logger = SemanticLogger[Servus]
end
```

Or give a service tree its own.

```ruby
class CustomBaseService::ApplicationService < Servus::Base
  self.logger = SemanticLogger[CustomBaseService]
end
```

Without configuration nothing changes. Servus still uses `Rails.logger`, or
`Logger.new($stdout)` when Rails is absent or has no logger.

See [Logging](https://zarpay.github.io/servus/features/logging) for the
inheritance rules and how to add tags to the configured logger.

## [1.0.2] - 2026-09-07

Two bugs in the generated per-service job classes. Both are silent, and both
surface somewhere other than where they were caused.

### Fixed

- **Services loaded before ActiveJob never published a job class.** The
  `inherited` hook that creates `Foo::ServiceJob` lives in the async extension,
  which is installed from `on_load(:active_job)`. Servus's own railtie
  force-loads `app/events/*_event.rb` in `to_prepare`, and every service named
  by an `enqueue` there loads with it — typically before anything has touched
  `ActiveJob::Base`. Those services got no job constant at all.

  A web process did not notice: `call_async` builds the class lazily on first
  use. A worker did — it resolves a job by its serialized name and never calls
  `call_async` — so every event-invoked async service failed deserialization
  with `ActiveJob::UnknownJobClassError`, and only once the event actually
  fired.

  Installing the extension now backfills job classes for services that are
  already defined, so every process has them after boot regardless of load
  order.

- **The generated job class overwrote an application class of the same name.**
  The `const_set` publishing `FooJob` was unconditional, so an app with a
  service `Foo` and its own `FooJob` had its job silently replaced. The
  constant survived and answered to `perform_later`, but lost its own constants
  and class methods — so the symptom was an `uninitialized constant
  FooJob::SOME_SETTING` in code with no apparent connection to Servus, and
  under production eager-load a `FooJob.perform_later` that ran the wrong thing
  entirely.

  A name the application already owns is now left alone, and the skip is logged
  naming both the service and the constant. The service keeps working
  synchronously; only its job goes unnamed, and because ActiveJob serializes
  jobs by class name, `call_async` on that one service now raises
  `Errors::JobNameConflictError` at the call site — enqueueing the unnamed job
  would succeed and then fail on the worker at deserialization, far from the
  cause. Event `enqueue` invocations go through `call_async` and raise the same
  error. A pending Zeitwerk autoload counts as the application's without being
  resolved, and a constant holding a job Servus generated earlier is still
  reclaimed, so development reloads are unaffected.


## [1.0.1] - 2026-08-28

Servus now accepts `json-schema` 6 as well as 5. The dependency was `~> 5`;
it is now `>= 5, < 7`.

Nothing about Servus changes. The gem touches exactly one method of the
library — `JSON::Validator.fully_validate` — and that method is unaffected by
the 6.0 release, whose breaking changes were a Ruby 3.2 floor, the removal of
an internal `data` ivar, and a URI caching fix. Servus already required Ruby
3.2, and never used the other two.

Both majors default to `JSON::Schema::Draft6` and handle `$ref` siblings
identically, so the schema semantics described in the shared-fragments guide
hold on either.

The range is deliberately wide rather than a move to `~> 6`. Applications that
pin `json-schema` 5 for their own reasons can upgrade Servus without being
forced to move both at once.

## [1.0.0] - 2026-08-26

Servus 1.0 makes a service's behaviour readable from the file that implements
it: contracts are declared inline, and there are no helpers that hide control
flow behind something shaped like a method call.

Servus resolved schemas from three places: the `schema` DSL, `ARGUMENTS_SCHEMA`
/ `RESULT_SCHEMA` / `FAILURE_SCHEMA` constants, and mirror-directory JSON files
under `app/schemas`. Two of those put a service's contract somewhere other than
the service — hidden in a sibling file, or resolved reflectively from a constant
name. Both are gone. A service's inputs and outputs are now stated in the file
that implements it.

The obvious cost of inline-only declaration is duplication, so this release also
adds a registry of reusable schema fragments that services reference with a
standard JSON Schema `$ref`. A service referencing a shared type still declares
that type explicitly; it just names it once.

The same reasoning removes `call!` and `run_service!`. Both wrapped `.call` and
diverted on failure — one by throwing, one by raising — so the same operation
had two calling conventions and a jump you had to know about rather than see.

### Added

- **Shared schemas**: register a reusable fragment with `Servus::Schema.register`
  and reference it from any service or event schema.

  ```ruby
  # config/initializers/servus_schemas.rb
  Servus::Schema.register('core', {
    '$defs' => { 'amount' => { 'type' => 'integer', 'minimum' => 0 } }
  })
  ```

  ```ruby
  class Treasury::TransferGold::Service < Servus::Base
    schema arguments: {
      type: 'object',
      properties: { gold_dragons: { '$ref' => '#/core/$defs/amount' } }
    }
  end
  ```

  Refs take one of two forms — `#/<key>` for a whole fragment, `#/<key>/<path>`
  for a path within it. Keys beside a `$ref` override the fragment they resolve
  to, so a shared shape can be re-described at the site that uses it.

  Compilation is lazy and memoized: a schema is compiled the first time it is
  read — by validation, by the test example builders, or by your own code — and
  a fragment referenced by two hundred services is expanded once. Registering a
  changed fragment invalidates every schema that depends on it.

  Lookups never return nil. An unregistered key raises
  `Servus::Schema::UnknownKeyError` naming the key, the schema being compiled,
  the chain of refs that led there, and the nearest registered key. Cycles raise
  `CircularReferenceError` naming every hop, and are detected on first
  recurrence rather than by exhausting a depth budget.

  See [Shared Schemas](https://zarpay.github.io/servus/features/shared-schemas).

- **`Servus::Schema.ref`** builds ref hashes without hand-writing the prefix and
  separator: `Servus::Schema.ref('core', '$defs', 'amount')`.

- **`Servus::Schema.fetch` reads a path within a fragment**, using the same
  addressing a `$ref` uses — `fetch('models::trade', '$defs', 'representation')`.
  A missing path raises `RefNotFoundError` listing what was available, rather
  than returning nil the way `dig` would.

- **`Servus::Schema.resolve(key, *path)`** returns a fragment or definition with
  all refs resolved — the compiled counterpart to `fetch`, and usually what
  application code outside a service wants:

  ```ruby
  schema = Servus::Schema.resolve('endpoints::trades::create', '$defs', 'request')
  JSON::Validator.fully_validate(schema, params.to_unsafe_h)
  ```

- **`Servus::Schema.compile_all`** returns every registered fragment with all
  refs resolved, keyed by name. The registry has no coupling to services or
  events, so an app can register contracts that have no service behind them —
  controller request and response shapes, say — and emit the whole thing as one
  JSON asset for an API description, docs, or client codegen.

  ```ruby
  File.write('schema.json', JSON.pretty_generate(Servus::Schema.compile_all))
  ```

- **Multiple events per trigger are documented.** A service has always been able
  to declare `emits` several times on the same trigger, each with its own block
  or `with:` payload builder, and all of them fire in declaration order. Nothing
  in the code changed — but the guidance did. The DSL's own documentation
  previously advised against the pattern, so the capability was effectively
  hidden. It now has a section in
  [Events](https://zarpay.github.io/servus/features/event-bus).

- **The service generator declares a schema by default.** Generated services now
  carry a real `schema arguments:/result:` declaration instead of a commented-out
  block. Required arguments are filled in from the generator's parameters, which
  is knowable; property types are left empty for you to fill in, which is not.
  An empty property schema accepts anything, so a fresh service enforces argument
  presence and nothing more until you type it. Unlike the YARD comments, the
  declaration survives `--no-docs` — it is code, not documentation.

- **Schemas are inherited.** A subclass of a schema-bearing service or event now
  inherits its contract and can override any part of it. Previously a subclass
  silently validated nothing.

### Changed

- **`schema` rejects an explicit `nil`.** `schema arguments: nil` now raises
  `ArgumentError`. Omitting a keyword still leaves any previously declared
  schema in place. An explicit `nil` is almost always a lookup that failed, and
  accepting it left the service silently unvalidated.

- **`schema` rejects unknown keywords.** `schema argument: {...}` used to be a
  no-op; it now raises `ArgumentError` listing the valid kinds.

- **Event payload schemas are compiled and cached.** They were previously read
  raw on every emission.

- **The schema cache is keyed by class and kind.** It was keyed by a file path
  derived from the class's namespace, with the final segment dropped — so
  `A::B::Service` and `A::B::Other` shared a cache entry and could silently
  share a schema.

- **`have_schema` no longer clears the global schema cache**, which discarded
  cache state belonging to unrelated examples. Because the matcher now compiles,
  it also fails on a schema that references an unregistered fragment — broken
  refs surface in CI rather than in production.

- **The service generator honours `config.services_dir`.** It hardcoded
  `app/services/`, so the one directory setting the generator docs listed for it
  did nothing. The event and guard generators already honoured theirs.

- **Event invocation is always asynchronous.** Services declared on an Event
  class are enqueued through ActiveJob; there is no inline option and no way to
  ask for one. Running a reaction inline put its latency and its failures back
  into the emitting service — an exception in a follow-up propagated through a
  service that had already succeeded, and its caller never received the result.
  That is the coupling events exist to remove, so the choice is gone rather than
  discouraged. The docs already carried a "prefer async invocation" warning;
  this makes it the behaviour.

  Consequently **events now require ActiveJob**, which makes them a Rails-only
  feature for the moment. Emitting an event whose Event class declares `enqueue`
  without ActiveJob loaded raises `Servus::Events::Errors::AsyncBackendMissingError`
  rather than the bare `NoMethodError` it used to. Servus's core — services,
  schemas, guards, and the bus itself — still works without Rails. A job adapter
  for non-Rails hosts is planned.

- **Enqueueing an anonymous service raises a named error.** ActiveJob resolves a
  job on the worker by its serialized class name, so a `Class.new(Servus::Base)`
  has nothing to serialize. This previously surfaced as
  `NoMethodError: undefined method 'demodulize' for nil`.

- **`JobEnqueueError` no longer swallows Servus's own errors.** `call_async`
  wrapped every exception, and under the `:inline` and `:test` adapters
  `perform_later` runs the service — so a service's own `ValidationError`
  surfaced as a misleading "Failed to enqueue". Servus errors now propagate
  unwrapped.

- **Emitting an event with no registered Event class now honours
  `require_event_payload_schema`.** The `emits` DSL skipped validation entirely
  when nothing was registered for the event name, so the one flag that exists to
  make a missing payload schema loud was silently bypassed on exactly the events
  that had no schema at all. With the flag on this now raises
  `SchemaRequiredError` naming the service and the event; with the flag off —
  the default — nothing changes.

- **`required_ruby_version` is now `>= 3.2.0`**, matching the versions actually
  tested. It claimed `>= 3.0.0` while CI ran 3.2, 3.3, and 3.4.

### Removed

- **Constant-based schemas.** `ARGUMENTS_SCHEMA`, `RESULT_SCHEMA`, and
  `FAILURE_SCHEMA` are no longer consulted.

- **File-based schemas.** JSON files under `app/schemas/<namespace>/` are no
  longer loaded, and the service generator no longer creates them.

- **`config.schemas_dir`, `config.schema_path_for`, and `config.schema_dir_for`**,
  which existed only to locate those files.

- **`Servus::Event.invoke`** — renamed to `enqueue`, which is what it now does.
  The old name survives only as a stub that raises pointing at the new one, since
  Event classes load at boot and a bare `NoMethodError` would read as a typo
  rather than a rename.

- **The `async:` option on event declarations.** Invocation is always
  asynchronous, so the option no longer means anything. Both `async: true` and
  `async: false` raise `ArgumentError` at declaration time — `async: false` in
  particular asked for behaviour that no longer exists, and silently giving it
  the opposite would be worse than refusing.

- **`Servus::Base#call!`** — the composition helper that returned a
  sub-service's `data` and halted the outer service on failure.

- **`ControllerHelpers#run_service!`** — the same idea at the controller
  boundary, returning `data` and raising on failure.

  Both read like ordinary method calls while hiding a non-local jump — `call!`
  threw to unwind the outer service, `run_service!` raised — and they gave the
  same operation two calling conventions depending on where you stood. Neither
  saw much adoption, and both worked against being able to read a service's
  control flow off the page. `run_service` and `render_service_error` are
  unaffected.

### Upgrading

Both removed tiers fail *silently*: a service whose only schema was a constant
or a JSON file will now run with no validation at all, and nothing will say so.
That makes this the one upgrade step worth doing exhaustively rather than
waiting for something to break.

**1. Find everything still using a removed tier.**

```bash
grep -rn 'ARGUMENTS_SCHEMA\|RESULT_SCHEMA\|FAILURE_SCHEMA' app/ lib/
find app/schemas -name '*.json'
```

**2. Move each one inline.** A constant becomes the DSL argument directly:

```ruby
# before
class Treasury::TransferGold::Service < Servus::Base
  ARGUMENTS_SCHEMA = { type: 'object', required: ['gold_dragons'] }.freeze
end

# after
class Treasury::TransferGold::Service < Servus::Base
  schema arguments: { type: 'object', required: ['gold_dragons'] }
end
```

A JSON file's contents become the same thing. Where several services shared a
file, register it as a fragment instead and `$ref` it from each — that is what
shared schemas are for.

**3. Make the gap impossible to miss.** Once migrated, turn on enforcement so a
service without a schema fails loudly instead of quietly validating nothing:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.require_service_arguments_schema = true
  config.require_service_result_schema    = true
  config.require_event_payload_schema     = true
end
```

One precondition if you enable `require_event_payload_schema`: every emitted
event name must resolve to a **loaded** Event class, because that's how a class
registers itself. Rails' railtie loads `app/events/**/*_event.rb` at boot, so
following that naming convention is enough. An Event class in a file that
doesn't match will look unregistered at emission time and raise even though it
has a schema.

If you would rather not enforce at runtime, the `have_schema` matcher does the
same job in CI:

```ruby
it { expect(described_class).to have_schema(:arguments) }
```

**Replacing `call!` and `run_service!`.** Both are mechanical. Find them with:

```bash
grep -rn 'call!\|run_service!' app/ lib/
```

`call!` returned the sub-service's data and passed its failure through, so:

```ruby
# before
transfer = call!(Treasury::TransferGold::Service, **args)
use(transfer.id)

# after
result = Treasury::TransferGold::Service.call(**args)
return result unless result.success?
use(result.data.id)
```

Note the shape change: `call!` handed you `data`, so anywhere you used its
return value now reads `result.data`. If the outer service wants to *handle* the
failure rather than pass it on, branch on `result.error` instead of returning.

`run_service!` raised on failure:

```ruby
# before
data = run_service!(Payments::RecordWebhook::Service, event: event)

# after
result = Payments::RecordWebhook::Service.call(event: event)
raise result.error unless result.success?
data = result.data
```

One behavioural difference worth knowing: `run_service!` also assigned
`@result`. If a view or an after-action hook reads `@result`, assign it
yourself, or use `run_service`, which still does.

**Migrating Event classes.** Every Event class with a declaration is affected.
The two errors chain, so following them is the whole migration:

```bash
grep -rn 'invoke ' app/events/ engines/*/app/events/
```

```ruby
# before
invoke Ledger::RecordEntry::Service, async: true do |payload|
  { amount: payload[:transferred] }
end

# after
enqueue Ledger::RecordEntry::Service do |payload|
  { amount: payload[:transferred] }
end
```

Any declaration that was *not* async now runs in a job instead of inline. That is
the point of the change, but it is a real behaviour difference: the emitting
service no longer waits for the reaction, and no longer fails when the reaction
fails. If something downstream depended on that ordering, it needs to move into
the emitting service, where it was really a step rather than a reaction.

Tests that assert on an Event class's effects need updating too — `call_service`
asserts a synchronous `.call` by default, and an Event class never makes one.
Add `.async`, or run jobs inline.

**Two smaller things to check.** If any code passes a possibly-nil value to
`schema` — for example from a lookup helper — that now raises instead of being
dropped; fix the lookup rather than restoring the nil. And if you subclass a
service that declares schemas, the subclass now inherits them, where before it
had none.

## [0.7.0] - 2026-08-15

### Added

- **Opt-in credential filtering in service-call logging**: new `Servus.config.log_filter_parameters`
  filters sensitive argument values out of `Servus::Support::Logger.log_call` lines via
  `ActiveSupport::ParameterFilter`. Accepts the same notations as Rails' parameter filtering
  (partial-match strings/symbols, regexps, procs). Filtered values appear as `[FILTERED]`:

  ```
  Calling Sessions::Resolve::Service with args: {token: "[FILTERED]"}
  ```

  Defaults to `[]` — no filtering — so Servus imposes nothing and existing logging behavior is
  unchanged. To enable it, set the keys you want masked in your app's initializer:

  ```ruby
  # config/initializers/servus.rb
  Servus.configure do |config|
    config.log_filter_parameters = [
      :passw, :email, :secret, :token, :_key, :crypt, :salt,
      :certificate, :otp, :ssn, :cvv, :cvc
    ]
  end
  ```

  Rails users can simply reuse their app's request-log filtering as the value:
  `config.log_filter_parameters = Rails.application.config.filter_parameters`.

  The assigned list is frozen — reconfigure by assigning a new list rather than mutating in place.

## [0.6.0] - 2026-07-21

### Added

- **Named job per service**: `.call_async` now enqueues a dedicated ActiveJob class generated for
  each service — `Treasury::TransferGold::Service` gets `Treasury::TransferGold::ServiceJob` — instead
  of a single generic `Servus::Extensions::Async::Job` for every invocation. Background dashboards
  (Sidekiq, GoodJob, …) now show a meaningful per-service job name, so metrics, retries, and log
  filtering align with the service that ran. These classes are generated automatically; you never
  write or reference them, and the public `.call_async` API is unchanged.

- **`async` DSL for per-service job configuration**: Services can declare their ActiveJob options via
  a class method — keyword shortcuts for the common cases plus a block, evaluated in the job class's
  context, for the full ActiveJob surface.

  ```ruby
  class Treasury::TransferGold::Service < Servus::Base
    async queue: :critical, priority: 10

    async do
      retry_on Gringotts::Timeout, wait: 5.seconds, attempts: 3
      discard_on ActiveJob::DeserializationError
    end
  end
  ```

  These are class-level defaults; options passed inline to `.call_async` are layered on top per
  enqueue and win for that call.

### Upgrading

Calling code is unaffected — `.call_async(**args)` on a service works exactly as before. Two things to
be aware of when deploying:

- **Drain your queues first.** The enqueue payload changed from `perform_later(name:, args:)` to
  `perform_later(**args)` (the job class now identifies the service). Jobs enqueued by an older
  version use the old shape and will not run after the upgrade, so let queues empty before deploying.
- **Workers must eager-load their services.** A job is resolved on the worker by its class name;
  Servus defines each service's job when the service class loads, so Rails' production eager-loading
  (the default) covers this. If you run workers with eager-loading off, ensure services get referenced
  before their jobs run.

Only relevant if you reached into the extension internals: `Job#perform` now takes `(**args)` instead
of `(name:, args:)`, and `Servus::Extensions::Async::Errors::ServiceNotFoundError` has been removed
(services are no longer resolved from a serialized name string).

## [0.5.2] - 2026-05-25

### Fixed

- **Proc/block context in `emits`**: Payload builder blocks and `if:`/`unless:` condition procs now
  execute bound to the service instance via `instance_exec`, matching the behaviour of Symbol method
  references. Previously, `builder.call(result)` left `self` as the class, so instance variables set
  during `#call` (e.g. `@my_flag`) were silently unreadable inside a block or lambda. Both forms now
  behave identically — `self` is always the service instance.

## [0.5.1] - 2026-05-25

### Added

- **Conditional emission on `emits`**: The `emits` macro now accepts `if:` and `unless:` options
  to gate whether an event fires at runtime. When the condition is not met, the event is completely
  skipped — no payload is built, no validation runs, and nothing reaches the bus. Both options accept
  a lambda/proc (receives the `result` object) or a Symbol naming a private instance method.
  Fully backwards compatible — existing `emits` declarations without conditions are unaffected.

  ```ruby
  emits :large_transfer_event, on: :success, if: ->(result) { result.data[:transferred] > 100 }
  emits :standard_transfer_event, on: :success, unless: ->(result) { result.data[:transferred] > 100 }
  emits :vip_transfer_event, on: :success, if: :vip_sender?
  ```

- **`failure_message_when_negated` on `emit_event` matcher**: `expect { }.not_to emit_event(:name)`
  now produces a clear failure message when the event was unexpectedly emitted.

- **`with:` option moved to `**options`**: The `emits` macro signature is now
  `emits(event_name, on:, **options, &block)` — `with:`, `if:`, and `unless:` are all uniform
  keyword options. No change to calling code; `emits :name, on: :success, with: :method` still works.

## [0.5.0] - 2026-05-07

### Breaking Changes

- **`Servus::EventHandler` removed** — use `Servus::Event`. The class represents the event itself,
  not a handler. Event classes serve three purposes: contract (name), validator (schema), and
  optional declarative routing (invoke declarations).
- **`handles :event_name` removed** — use `event_name :name`, or omit it entirely to infer the
  name from the class (e.g. `OrderPlaced` → `:order_placed`). Inference is triggered by
  `ensure_registered!` at boot time via the Railtie.
- **`Bus.register_handler` / `Bus.handlers_for` removed** — replaced by `Bus.register_event`
  (single Event per name) and `Bus.event_for` (returns one class, not an array).
- **`Bus.emit` now delegates through configurable routers** — instead of dispatching via
  ActiveSupport::Notifications handler subscriptions, the Bus iterates `config.routers`,
  collects Invocation objects, deduplicates by key (first wins), and executes.
  ActiveSupport::Notifications is still used to wrap dispatch for `subscribe_all`.
- **`validate_all_handlers!` removed** — the ObjectSpace-scanning validation added complexity
  for little value. Orphaned events surface quickly at runtime.
- **`strict_event_validation` config removed** — no longer applicable without `validate_all_handlers!`.
- **`OrphanedHandlerError` removed** — no longer raised by anything.
- **`invoke` block now optional** — omitting the block passes the full payload as params.
- **Generator `servus:event_handler` replaced by `servus:event`** — generates `app/events/name.rb`
  (no `_handler` suffix), class inherits from `ApplicationEvent`, event name inferred.
- **Railtie loads `**/*.rb` from events_dir** — instead of `**/*_handler.rb`.

### Added

- **`Servus::Events::Router`** — abstract base class for event routers. Implement `#resolve(event_name, payload)`
  to return an array of `Invocation` objects.
- **`Servus::Events::ClassRouter`** — default router that reads `invoke` declarations from Event classes.
  Ships as the default when no routers are configured.
- **`Servus::Events::Invocation`** — value object representing a resolved service call. Attributes:
  `service`, `params`, `options`. Methods: `#execute` (sync or async), `#key` (SHA-256 dedup key).
- **`config.routers`** — ordered array of routers. Defaults to `[ClassRouter.new]`. The Bus iterates
  in order, deduplicates invocations by key, and executes.
- **`Event.invocations_for(payload)`** — returns `Invocation` objects with conditions already evaluated.
  This is what routers call to resolve actions from Event class declarations.
- **`Event.ensure_registered!`** — infers event name from class name and registers with the Bus.
  Called automatically by the Railtie after loading event files.

## [0.4.0] - 2026-04-30

### Breaking Changes

- **`Guard#test` is now zero-arg**: Subclasses of `Servus::Guard` must define `test` without arguments,
  reading call arguments via `method_missing` on the instance (e.g., `amount` rather than receiving
  `amount:` as a kwarg). Previously, `execute!` passed the same kwargs to both `new` and `test`, which
  was redundant since `initialize` already stores them as `@kwargs`. Guards with `def test(**)` or
  `def test(foo:)` signatures must be updated — the scaffold generator and built-in guards
  (`Presence`, `Truthy`, `Falsey`, `State`) have all been updated to the new pattern.
- **Event payload validation on emits DSL**: Payload schemas are now validated when events are
  emitted via the `emits` DSL, not just via `Handler.emit`. Services emitting payloads that don't
  match handler schemas will now raise `ValidationError`.

### Added

- **Service invocation lockdown**: `Servus::Base` now privatizes `.new` and any instance-level
  `#call` so services must be invoked through the class-level `.call` pipeline. This guarantees
  argument validation, logging, benchmarking, guards, result validation, and event emission are
  never silently skipped by calling `MyService.new.call` directly. Enabled by default; opt out
  with `Servus.configure { |c| c.lockdown_enabled = false }`. Implemented as
  `Servus::Support::Lockdown` and gated by a new `Servus::Config#lockdown_enabled` flag.
- **`call!` service composition helper**: Instance method on `Servus::Base`. Invokes a
  sub-service from within a service's `#call` and returns its data on success; on failure,
  halts the outer service with the sub-service's Response unchanged (same error object,
  message, code, http_status).
- **`run_service!` controller helper**: Bang counterpart to `run_service` on
  `Servus::Helpers::ControllerHelpers`. Stores the full Response in `@result` the same way
  `run_service` does, then returns the service's data on success or raises the failure's
  `ServiceError` otherwise — for paths where an exception is preferable to rendering a
  JSON error.
- **Schema enforcement config**: Three new config flags — `require_service_arguments_schema`,
  `require_service_result_schema`, and `require_event_payload_schema` — raise
  `SchemaRequiredError` when a service or handler is invoked without the corresponding schema.
  All default to `false`.
- **`SchemaRequiredError`**: New error class raised when schema enforcement is enabled and a
  schema is missing.
- **Response assertion matchers**: `be_service_success`, `be_service_failure(ErrorClass)`, and
  `be_guard_failure(code)` RSpec matchers with `.with_message` chaining for concise response
  assertions.
- **`have_schema` matcher**: RSpec matcher for asserting schema presence on services
  (`:arguments`, `:result`, `:failure`) and event handlers (`:payload`).
- **Response builder test helpers**: `servus_success_response(data)` and
  `servus_failure_response(message, data:, type:)` in `ExampleBuilders` for building mock
  responses without calling the constructor directly.
- **Guard failure logging**: Guard failures are now logged at `warn` level with the error message.
- **Event emission logging**: Event emissions are logged at `info` level with the event name and payload.
- **`Bus.subscribe_all`**: Subscribe to all Servus event emissions with a clean API. Yields
  `event_name` and `payload` as positional args, plus `started_at:`, `finished_at:`, and `id:`
  as keyword args.
- **`config.tests_dir`**: Configurable directory for generator spec output (default: `"spec"`).

## [0.3.0] - 2026-04-03

### Breaking Changes

- **Failure responses can now carry data**: `failure()` accepts an optional `data:` kwarg. Previously,
  `result.data` was guaranteed to be `nil` on failure. Code that checks `result.data` for truthiness
  to determine success/failure must switch to `result.success?` or `result.failure?`.
  See the [Failure response docs](site/core/responses.md) for details.
- **`Response#with_data` removed**: Replaced by the `data:` kwarg on `failure()`. The `with_data` method
  allowed arbitrary mutation of responses after creation, bypassing schema validation.

### Added

- **`lazily` resolver DSL**: Declare lazy record resolvers on services with `lazily :user, finds: User`.
  Accepts either an ID or an already-loaded instance — resolves on first access, memoizes the result.
  Supports custom columns (`by: :uuid`), array input (via `.where`), and dry-initializer compatibility.
  Loaded as an extension via Railtie when ActiveRecord is present.
- **Failure data support**: `failure()` accepts an optional `data:` keyword argument for attaching
  structured data to failure responses (e.g., `failure("Declined", data: { reason: "insufficient_funds" })`).
  Defaults to `nil` for backwards compatibility with services that don't use it.
- **Failure schema validation**: Define a `failure` schema via the `schema` DSL, `FAILURE_SCHEMA` constant,
  or `failure.json` file. When present, failure response data is validated against it — just like success
  results are validated against `result` schemas.
- **`servus_failure_example` test helper**: Extracts example values from a service's `failure` schema,
  returning a failure `Response` for use in tests.
- **`failure?` predicate on Response**: Complement to `success?` for cleaner conditional handling.
- **`DataObject` wrapper for response data**: Hash data returned by services is wrapped in a read-only
  `DataObject` that supports accessor-style access (`result.data.user.email`) alongside bracket access
  (`result.data[:user]`). Nested Hashes and Hashes inside Arrays are recursively wrapped. Non-Hash values
  (models, nil) pass through unwrapped.

## [0.2.1] - 2025-12-20

### Added

- **EventHandler Scheduling Options**: Extended the `invoke` DSL to support ActiveJob scheduling options
  - `:wait` - delay execution (e.g., `5.minutes`)
  - `:wait_until` - schedule for specific time
  - `:priority` - job priority
  - `:job_options` - additional ActiveJob options
  - Options are passed through to `call_async`, enabling delayed and scheduled event handling

- **Custom HTTP Error Classes**: Added granular error classes for HTTP status handling
  - Error classes for common HTTP statuses (400, 401, 403, 404, 409, 422, 429, 500, 502, 503, 504)
  - Each error class has appropriate `http_status` and default `code`/`message`
  - Enables more precise error handling and cleaner rescue blocks

## [0.2.0] - 2025-12-16

### Added

- **Guards System**: Reusable validation rules with rich error responses
  - `Servus::Guard` base class for creating custom guards
  - `Servus::Guards` module included in services with `enforce_*!` and `check_*?` methods
  - Built-in guards:
    - `PresenceGuard` - validates values are present (not nil or empty)
    - `TruthyGuard` - validates object attributes are truthy
    - `FalseyGuard` - validates object attributes are falsey
    - `StateGuard` - validates object attributes match expected value(s)
  - Guards auto-define methods when classes inherit from `Servus::Guard`
  - Guard DSL: `http_status`, `error_code`, `message` with interpolation support
  - Multiple message template formats: String, I18n Symbol, inline Hash, Proc
  - Rails auto-loading from `app/guards/*_guard.rb`
  - Configuration options: `guards_dir`, `include_default_guards`

- **GuardError**: New error class for guard validation failures
  - Custom `code` and `http_status` per guard
  - Services catch `:guard_failure` and wrap in failure response automatically

### Changed

- **Error API Refactored**: Cleaner separation of HTTP status and error body
  - All errors now have `http_status` method returning Rails status symbol
  - `api_error` returns `{ code:, message: }` for response body only
  - Follows community conventions (Stripe, JSON:API) where HTTP status is in header

- **Controller Helpers Refactored**:
  - Renamed `render_service_object_error` to `render_service_error`
  - Now takes error object directly instead of `api_error` hash
  - Response format: `{ error: { code:, message: } }` with status from `error.http_status`

### Breaking Changes

- `render_service_object_error` renamed to `render_service_error`
- `render_service_error` now accepts error object, not hash: `render_service_error(result.error)` instead of `render_service_error(result.error.api_error)`
- Error response JSON structure changed from `{ code:, message: }` to `{ error: { code:, message: } }`

## [0.1.6] - 2025-12-06

### Fixed

- Make `emit_events_for` public in `Servus::Events::Emitter` to allow external event emission

## [0.1.5] - 2025-12-03

### Added

- **Event Bus Architecture**: Introduced event-driven architecture for decoupling service logic from side effects
  - `Servus::EventHandler` base class for creating event handlers that subscribe to events and invoke services
  - `emits` DSL on `Servus::Base` for declaring events that fire on `:success`, `:failure`, or `:error!`
  - `Servus::Events::Bus` for routing events to handlers via ActiveSupport::Notifications
  - Rails generator: `rails g servus:event_handler event_name` creates handler and spec files
  - Event handlers auto-load from `app/events/` directory in Rails applications

- **Event Payload Validation**: JSON Schema validation for event payloads
  - `schema payload: {...}` DSL on EventHandler for declaring payload schemas
  - Validation occurs when events are emitted via `EventHandler.emit(payload)`

- **Event Testing Matchers**: RSpec matchers for testing event emission
  - `emit_event(:event_name)` matcher to assert events are emitted
  - `emit_event(:event_name).with(payload)` for payload assertions
  - `call_service(ServiceClass).with(args)` matcher for handler testing
  - `call_service(ServiceClass).async` for async invocation testing

- **Configuration Options**: New and updated configuration settings
  - `config.schemas_dir` - Directory for JSON schema files (default: `app/schemas`)
  - `config.services_dir` - Directory for service files (default: `app/services`)
  - `config.events_dir` - Directory for event handlers (default: `app/events`)
  - `config.strict_event_validation` - Validate handlers subscribe to emitted events (default: `true`)
  - `Servus::EventHandler.validate_all_handlers!` for CI validation of handler-event mappings

- **Generator Improvements**: Enhanced service and event handler generators
  - Service templates now include comprehensive YARD documentation
  - Service spec templates include example test patterns
  - JSON schema templates include proper structure with `$schema` reference
  - Event handler templates include full documentation and examples
  - `--no-docs` flag to skip documentation comments in generated files

### Changed

- Updated execution flow to include event emission after result validation
- Enhanced Railtie to auto-load event handlers and clear the event bus on reload in development

## [0.1.4] - 2025-11-21

### Added

- **Schema DSL method**: `schema arguments: {...}, result: {...}` syntax for cleaner schema definition.
  Fully backwards compatible with existing `ARGUMENTS_SCHEMA` and `RESULT_SCHEMA` constants.
- **Test helpers**: `servus_arguments_example` and `servus_result_example` for extracting example values
  from schemas in tests
- **`rescue_from` block support**: Override the default failure handler with a custom block
- **YARD documentation**: Configuration with README homepage and markdown file support

### Fixed

- YARD link resolution warnings in documentation

## [0.1.3] - 2025-10-10

### Added

- **`call_async`**: Enqueue service calls as background jobs via ActiveJob
- **`Async::Job`**: Job class for async enqueueing with support for ActiveJob `set` options

## [0.1.1] - 2025-08-20

### Added

- **`rescue_from`**: Rescue from standard errors and convert them to failure responses with custom error types
- **Controller helpers**: `run_service` and `render_service_object_error` in `Servus::Helpers::ControllerHelpers`

### Fixed

- All rubocop warnings

## [0.1.0] - 2025-04-28

- Initial release
