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
#
# ---------------------------------------------------------------------------
# A trap worth knowing about
# ---------------------------------------------------------------------------
#
# `config.include_default_guards` is read at *require* time, inside the gem's
# own `guards.rb`, not when you assign it. By the time an initializer runs,
# `require "servus"` has already happened and the built-in guards are already
# loaded. Setting it to false here would have no effect.
#
# To actually disable the built-ins you would need to set it before the gem is
# required — e.g. in `config/application.rb` before `Bundler.require`. This demo
# leaves them on, which is the default and what almost every app wants.

# ---------------------------------------------------------------------------
# Load ActiveJob before any service class is defined
# ---------------------------------------------------------------------------
#
# Servus adds `.call_async` and the `async` DSL to services through the
# railtie's `ActiveSupport.on_load(:active_job)` hook. That hook fires when
# `ActiveJob::Base` is first loaded — and Rails autoloads it lazily.
#
# In production that happens for free: eager loading loads
# `app/jobs/application_job.rb`, which subclasses `ActiveJob::Base`. In
# development, eager loading is off and nothing touches it, so the hook never
# fires and a service whose class body calls `async queue: :treasury` dies with
#
#     undefined method 'async' for class Treasury::TransferGold::Service
#
# The asymmetry is nasty because it works in production and under RSpec (which
# loads ActiveJob for its own test helpers) and fails only in `bin/rails
# console` and `bin/rails runner`. Requiring it here makes the behaviour the
# same everywhere.
require "active_job/base"

require Rails.root.join("config/schemas/westeros")

Servus.configure do |config|
  # ---------------------------------------------------------------------------
  # Directory settings
  # ---------------------------------------------------------------------------
  #
  # These do two different jobs, which is easy to miss:
  #
  #   - `events_dir` and `guards_dir` are eager-required by the railtie on every
  #     boot and reload. Event classes must live under `events_dir` matching
  #     `*_event.rb` or they never register with the Bus; guards must live under
  #     `guards_dir` matching `*_guard.rb` or their `enforce_*!` methods are
  #     never defined.
  #   - `services_dir` and `tests_dir` are used only by the generators. Services
  #     are autoloaded by Rails like any other class.
  config.services_dir = "app/services"
  config.events_dir   = "app/events"
  config.guards_dir   = "app/guards"
  config.tests_dir    = "spec"

  # ---------------------------------------------------------------------------
  # Schema enforcement
  # ---------------------------------------------------------------------------
  #
  # All three default to false. This demo turns on arguments and payload
  # enforcement so that a service or event without a contract fails loudly
  # rather than silently validating nothing — which is the whole argument
  # behind inline schemas.
  #
  # `require_service_result_schema` is deliberately left OFF so the harness can
  # also demonstrate a service that returns unvalidated data (see
  # `Citadel::ConsultRecords::Service`). Turning all three on is the stricter
  # posture most production apps should adopt.
  config.require_service_arguments_schema = true
  config.require_service_result_schema    = false
  config.require_event_payload_schema     = true

  # ---------------------------------------------------------------------------
  # The error catalog
  # ---------------------------------------------------------------------------
  #
  # `errors_path` is where the catalog is read from: a path or a glob,
  # relative to `config.root`, which the railtie sets to Rails.root. The
  # default is one file, config/servus/errors.yml. This app splits its catalog
  # by domain, so it uses a glob and every match is read into one catalog.
  # Servus::Errors.files lists what was read, and Servus::Errors.reload! reads
  # it again.
  #
  # `error_catalog` is :open by default: a failure may name a code from the
  # catalog or just a kind, as Citadel::ConsultRecords does for a failure that
  # has no code yet. :strict refuses those with UncataloguedError, so every
  # failure a service can produce is written down in the catalog. That
  # includes a `rescue_from ..., use:` that names a kind and a guard that
  # declares no `error`.
  #
  # `rails g servus:install` writes a starter catalog and this initializer.
  config.errors_path   = "config/servus/errors/*.yml"
  config.error_catalog = :open

  # ---------------------------------------------------------------------------
  # Streams
  # ---------------------------------------------------------------------------
  #
  # How many values of a stream are checked against a service's `stream`
  # schema: :first (the default), :all or :off. A service can choose for
  # itself, as Ledger::StreamEntries does.
  config.stream_validation = :first

  # ---------------------------------------------------------------------------
  # Lockdown
  # ---------------------------------------------------------------------------
  #
  # When true (the default), `.new` is private on every service and instance
  # `#call` is privatised automatically. Callers must go through `.call`, which
  # is what runs validation, logging, benchmarking, guards, and event emission.
  #
  # Bypassing it would skip all of that silently, so the gem makes it
  # impossible rather than merely discouraged.
  config.lockdown_enabled = true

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
  # Event payload enricher
  # ---------------------------------------------------------------------------
  #
  # A callable that every event payload passes through before it is validated,
  # for the fields every event should carry. It is given the payload as built,
  # the event's name and the service instance emitting it.
  #
  # `service` is nil when the event comes from `Event.emit` rather than an
  # `emits` declaration; those payloads go out as built. A failure's default
  # payload is the error, hence `to_h`.
  #
  # DecreeBroadcastEvent requires `emitted_by` in its schema.
  config.event_payload_enricher = lambda do |payload, event_name:, service:|
    service ? payload.to_h.merge(emitted_by: service.class.name) : payload
  end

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
