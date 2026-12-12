# frozen_string_literal: true

# =============================================================================
# Servus configuration and schema registry
# =============================================================================
#
# This file does two jobs:
#
#   1. Sets the options this app changes on `Servus.config`.
#   2. Registers the shared schema fragments that services reference by `$ref`.
#
# Settings left at their defaults are not written here:
#
#   - `services_dir`, `events_dir`, `guards_dir`, `tests_dir`: app/services,
#     app/events, app/guards and spec. The railtie loads every `*_event.rb`
#     under `events_dir` on boot and reload; the other three are read only by
#     the generators.
#   - `require_service_result_schema`: false, so a service may return data no
#     schema checks, as Citadel::ConsultRecords::Service does.
#   - `stream_validation`: :first, which checks the first value a stream
#     writes. Ledger::StreamEntries::Service chooses :all for itself.
#   - `logging`: true. One line as a call starts, one as it completes or
#     declines, and one per stream and event.
#   - `logger`: unset, so Servus writes through `Rails.logger`.
#
# Read this first — every other file in the app assumes what is set here.

require Rails.root.join("config/schemas/westeros")

Servus.configure do |config|
  # ---------------------------------------------------------------------------
  # Schema enforcement
  # ---------------------------------------------------------------------------
  #
  # An event must have a payload schema, so one without a contract is refused
  # rather than emitted unchecked. The default is false.
  #
  # There is no setting for arguments: a service or a guard takes only the
  # arguments its `arguments:` schema lists, and one with no arguments schema
  # takes none.
  config.require_event_payload_schema = true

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
  # Who is acting. Servus runs this lambda where work starts, and the work
  # runs in what it returns:
  #
  #   - around every controller action, after the before_action callbacks,
  #     so it can read Current, which ApiController sets. The request id is
  #     the correlation id.
  #   - around a Servus job that was enqueued outside any context, such as
  #     one a scheduler or the console enqueued. The job id is the
  #     correlation id. Current is empty there, so the actor is nil.
  #
  # And it runs again as an event is emitted and as a Servus job is made,
  # laid over the context of the work, so each says who is acting then.
  # There, what Servus.with_context gave stays as given, and a nil leaves
  # the value the work began with.
  #
  # The lambda runs inside the controller, the job, the emitting service or
  # the event class. This one says `via` only inside a controller, and nil
  # everywhere else, so a job or an event of a request still says "api".
  # Each key other than `actor` and `correlation_id` becomes an attribute.
  # The actor is plain data, a string, so jobs and events can carry it.
  config.default_context = lambda do
    { actor: Current.house&.to_global_id&.to_s, via: ("api" if is_a?(ActionController::Metal)) }
  end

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
