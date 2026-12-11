# frozen_string_literal: true

# =============================================================================
# Servus configuration and schema registry
# =============================================================================
#
# This file is the gem's configuration surface. It does two jobs:
#
#   1. Sets every option on `Servus.config`, with a note on what each one does.
#   2. Registers the shared schema fragments that services reference by `$ref`.
#
# Read this first — every other file in the app assumes what is set here.

require Rails.root.join("config/schemas/westeros")

Servus.configure do |config|
  # ---------------------------------------------------------------------------
  # Directory settings
  # ---------------------------------------------------------------------------
  #
  # These do two different jobs, which is easy to miss:
  #
  #   - `events_dir` is eager-required by the railtie on every boot and
  #     reload. Event classes must live under it, matching `*_event.rb`, or
  #     they never register with the Bus.
  #   - `services_dir`, `guards_dir` and `tests_dir` are used only by the
  #     generators. Services and guards are named where they are used, so
  #     Rails autoloads them like any other class.
  config.services_dir = "app/services"
  config.events_dir   = "app/events"
  config.guards_dir   = "app/guards"
  config.tests_dir    = "spec"

  # ---------------------------------------------------------------------------
  # Schema enforcement
  # ---------------------------------------------------------------------------
  #
  # Both default to false. There is no setting for arguments: a service or a
  # guard takes only the arguments its `arguments:` schema lists, and one
  # with no arguments schema takes none.
  #
  # This demo turns on payload enforcement so that an event without a
  # contract fails loudly rather than silently validating nothing — which is
  # the whole argument behind inline schemas.
  #
  # `require_service_result_schema` is deliberately left OFF so the harness can
  # also demonstrate a service that returns unvalidated data (see
  # `Citadel::ConsultRecords::Service`). Turning both on is the stricter
  # posture most production apps should adopt.
  config.require_service_result_schema    = false
  config.require_event_payload_schema     = true

  # ---------------------------------------------------------------------------
  # The code catalog
  # ---------------------------------------------------------------------------
  #
  # `codes_path` is where the catalog is read from: a path or a glob,
  # relative to `config.root`, which the railtie sets to Rails.root. The
  # default, config/servus/codes/**/*.yml, also reads subfolders. This app
  # splits its catalog by domain into files at the top of that folder, and
  # every match is read into one catalog.
  # Servus::Codes.files lists what was read, and Servus::Codes.reload! reads
  # it again.
  #
  # Every decline names the full code of an entry in the catalog, so every
  # decline a service can produce is written down here.
  #
  # `rails g servus:install` writes a starter catalog and this initializer.
  config.codes_path = "config/servus/codes/*.yml"

  # ---------------------------------------------------------------------------
  # Streams
  # ---------------------------------------------------------------------------
  #
  # How many values of a stream are checked against a service's `stream`
  # schema: :first (the default), :all or :off. A service can choose for
  # itself, as Ledger::StreamEntries does.
  config.stream_validation = :first

  # ---------------------------------------------------------------------------
  # Log filtering
  # ---------------------------------------------------------------------------
  #
  # Servus logs every service call with its arguments. Anything matching these
  # patterns is rendered as `[FILTERED]`. Reusing Rails' own request-log
  # filtering keeps one list rather than two.
  #
  # Note this covers *service arguments* only — event payloads are not filtered.
  config.log_filter_parameters = Rails.application.config.filter_parameters

  # ---------------------------------------------------------------------------
  # Default context
  # ---------------------------------------------------------------------------
  #
  # The context work runs in when none was carried. Servus runs this lambda
  # in two places:
  #
  #   - around every controller action, after the before_action callbacks,
  #     so it can read Current, which ApiController sets. The request id is
  #     the correlation id.
  #   - around a Servus job that was enqueued outside any context, such as
  #     one a scheduler or the console enqueued. The job id is the
  #     correlation id. Current is empty there, so the actor is nil.
  #
  # The lambda runs inside the controller or the job, so `is_a?` tells them
  # apart. A job enqueued during a request carries that request's context,
  # and the lambda does not run for it. Each key other than `actor` and
  # `correlation_id` becomes an attribute. The actor is plain data, a
  # string, so jobs and events can carry it.
  config.default_context = lambda do
    { actor: Current.house&.to_global_id&.to_s, via: is_a?(ActionController::Metal) ? "api" : "job" }
  end

  # ---------------------------------------------------------------------------
  # Logging
  # ---------------------------------------------------------------------------
  #
  # On by default: one line as a call starts, one as it completes or declines
  # (with the queries it ran), and one per stream and event. Set it to false
  # when the app logs or traces from the call.servus and emit.servus
  # notifications itself.
  config.logging = true

  # ---------------------------------------------------------------------------
  # Logger
  # ---------------------------------------------------------------------------
  #
  # Left unset, so Servus writes through `Rails.logger`. Assign a logger here
  # to send every service's lines somewhere else, or assign one to a single
  # service class with `self.logger = ...` and its subclasses follow.
  # `Servus.logger` is whichever of those is in effect.
  #
  # config.logger = ActiveSupport::Logger.new(Rails.root.join("log/servus.log"))

  # ---------------------------------------------------------------------------
  # Routers
  # ---------------------------------------------------------------------------
  #
  # The Bus asks each router in order for invocations, then deduplicates by
  # identity. `ClassRouter` is the default and reads `enqueue` declarations off
  # Event classes. `RavenRosterRouter` is a custom router this app adds to show
  # that routing is an extension point — see app/routers/raven_roster_router.rb.
  # `DecreeDigestRouter` schedules its reaction for a time worked out when the
  # event is emitted — see app/routers/decree_digest_router.rb.
  #
  # Assigned in `to_prepare` rather than here because the custom routers are
  # autoloaded constants, and holding a reference to one across a reload would
  # keep a stale class alive.
end

Rails.application.config.to_prepare do
  Servus.config.routers = [
    Servus::Events::ClassRouter.new,
    RavenRosterRouter.new,
    DecreeDigestRouter.new
  ]

  # ---------------------------------------------------------------------------
  # Shared schema fragments
  # ---------------------------------------------------------------------------
  #
  # Registered under short keys that services reference as
  # `{ '$ref' => '#/core/$defs/gold_dragons' }`.
  #
  # Registering the same key with an identical value is a no-op, so running
  # this on every reload is safe. Registering a *different* value logs a
  # warning and rebuilds every compiled schema that referenced it.
  Servus::Schema.register("core", WesterosSchemas::CORE)
  Servus::Schema.register("houses", WesterosSchemas::HOUSES)
end
