# Configuration

Servus works without any configuration. All settings have sensible defaults. When you need to customize, create an initializer:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|

  # ── Directory Settings ──────────────────────────────────────────────
  # Controls where Servus looks for Event classes, guards, and services.
  # These paths are relative to Rails.root. Generators also use these
  # paths when creating new files.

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

  # ── Error Catalog ───────────────────────────────────────────────────
  # Where the error catalog is read from: a YAML file, or a glob of
  # files. Relative paths are taken from Rails.root.

  config.errors_path = "config/servus/errors.yml"  # default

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
  # teams that want to enforce schemas across all services.

  config.require_service_arguments_schema = false  # default: false
  config.require_service_result_schema    = false  # default: false
  config.require_event_payload_schema     = false  # default: false

  # ── Event Payloads ──────────────────────────────────────────────────
  # A callable every event payload passes through before it is
  # validated, to add what every event carries. service is the service
  # emitting the event, or nil for SomeEvent.emit(payload).
  # Defaults to nil: payloads are emitted as built.

  config.event_payload_enricher = lambda do |payload, event_name:, service:|
    payload.merge(meta: { actor: Current.user&.id })
  end

  # ── Logger ──────────────────────────────────────────────────────────
  # The logger Servus writes through. Left nil (the default), Servus
  # uses Rails.logger.

  config.logger = nil  # default: nil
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

## Built-in guards

Servus ships four guards: `PresenceGuard`, `TruthyGuard`, `FalseyGuard` and `StateGuard`. They are loaded when the gem is required, which in a Rails application is before any initializer runs, so `config.include_default_guards = false` in `config/initializers/servus.rb` has no effect. To leave them out, require the gem yourself and turn the setting off between loading its config and loading the rest:

```ruby
# Gemfile
gem "servus", require: false

# config/application.rb, after Bundler.require
require "servus/config"
Servus.config.include_default_guards = false  # default: true
require "servus"
```

Your own guards still load from `guards_dir`.

See [Logging](/features/logging#logger-configuration) and [Adding the same metadata to every event](/features/event-bus#adding-the-same-metadata-to-every-event) for the logger and the enricher.
