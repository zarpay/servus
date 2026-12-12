# Configuration

Servus works without any configuration. All settings have sensible defaults. When you need to customize, create an initializer:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|

  # ── Directory Settings ──────────────────────────────────────────────
  # Relative to Rails.root. The Railtie loads every *_event.rb under
  # events_dir. The generators write services, events and guards to
  # these directories, and their specs under tests_dir. Services and
  # guards are autoloaded by Rails like any other class.

  config.services_dir = "app/services"  # default: "app/services"
  config.events_dir   = "app/events"    # default: "app/events"
  config.guards_dir   = "app/guards"    # default: "app/guards"
  config.tests_dir    = "spec"          # default: "spec"

  # ── Routers ────────────────────────────────────────────────────────
  # Ordered list of routers that resolve service invocations for events.
  # The Bus asks each router in order, drops duplicate invocations by
  # key (the first wins), and enqueues the rest. Defaults to
  # [Servus::Events::ClassRouter.new], which reads enqueue declarations
  # from Event classes. A router of your own that Rails autoloads is
  # assigned in a to_prepare block instead (see below).

  config.routers = [Servus::Events::ClassRouter.new]  # default

  # ── Code Catalog ────────────────────────────────────────────────────
  # Where the code catalog is read from: a YAML file, or a glob of
  # files. Relative paths are taken from Rails.root.

  config.codes_path = "config/servus/codes/**/*.yml"  # default

  # ── Streaming ───────────────────────────────────────────────────────
  # Which values of a stream are checked against the service's stream
  # schema: :all of them, only the :first, or none (:off). A service
  # can set its own with stream_validation.

  config.stream_validation = :first  # default: :first

  # ── Log Filtering ───────────────────────────────────────────────────
  # Filters sensitive argument values out of Servus's service-call log
  # lines (shown as [FILTERED]). Accepts the same notations as
  # ActiveSupport::ParameterFilter: partial-match strings/symbols,
  # regexps, and procs. Defaults to [] (no filtering).
  # Rails users can simply reuse their app's request-log filtering:
  # config.log_filter_parameters = Rails.application.config.filter_parameters

  config.log_filter_parameters = [                                    # default: []
    :passw, :email, :secret, :token, :_key, :crypt, :salt,
    :certificate, :otp, :ssn, :cvv, :cvc
  ]

  # ── Schema Enforcement ─────────────────────────────────────────────
  # When true, Servus raises SchemaRequiredError if a service or Event
  # class is used without the corresponding schema defined. Useful for
  # teams that want to enforce schemas across all services. There is no
  # setting for arguments: a service without an arguments schema takes
  # no arguments.

  config.require_service_result_schema = false  # default: false
  config.require_event_payload_schema  = false  # default: false

  # ── Default Context ─────────────────────────────────────────────────
  # The context work runs in when none was carried: a lambda that returns
  # a Hash for Servus.with_context (actor, an optional correlation_id, and
  # any other keys as attributes). It runs around each controller action,
  # after the before_action callbacks, with the request id as correlation
  # id, and around a Servus job enqueued outside any context, with the job
  # id. Defaults to nil: no context is set.

  config.default_context = -> { { actor: Current.user&.to_global_id&.to_s, tenant_id: Current.tenant&.id } }

  # A lambda that says who is acting right now, read as each event is
  # emitted and as each Servus job is made, and laid over the current
  # context. For an application where that changes while work is under
  # way. Defaults to nil.

  config.live_context = nil  # default: nil

  # ── Logger ──────────────────────────────────────────────────────────
  # The logger Servus writes through. Left nil (the default), Servus
  # uses Rails.logger.

  config.logger = nil  # default: nil

  # ── Log Lines ───────────────────────────────────────────────────────
  # Whether Servus writes its log lines: one as a call starts, one as it
  # ends, and one for each stream and event. Turn it off when the
  # application logs or traces from the call.servus, stream.servus and
  # emit.servus notifications itself. The notifications are sent either way.

  config.logging = true  # default: true
end
```

A router your application defines lives in an autoloaded directory, so Rails can reload it. Assign the routers in a `to_prepare` block, which runs again after each reload, rather than holding the class in the `configure` block:

```ruby
# config/initializers/servus.rb
Rails.application.config.to_prepare do
  Servus.config.routers = [
    Servus::Events::ClassRouter.new,
    MyApp::DataDrivenRouter.new
  ]
end
```

See [Logging](/features/logging#logger-configuration) for the logger and the log lines.

See [The default context](/features/context#the-default-context) for `default_context` and [The live context](/features/context#the-live-context) for `live_context`. What it returns reaches every event's [metadata](/features/event-bus#metadata), so who acted or which tenant an event happened in is not part of its payload.
