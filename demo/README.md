# servus demo — an annotated Rails harness

> **You are reading the demo package readme.** This Rails app lives inside the
> `zarpay/servus` repository as a sibling of [`gem/`](../gem) and
> [`site/`](../site). See the [root README](../README.md) for the layout.

A Rails 8.1 application whose only purpose is to exercise every public feature
of the [`servus`](../gem) gem in realistic use. Every file is annotated as a
textbook, so the app can be read to learn the library in context rather than in
isolation.

## Why this exists

Three audiences at once:

1. **Library users** — the four domains below show idiomatic patterns for each
   feature, with inline commentary explaining *why* each choice was made and
   what it costs.
2. **Library contributors** — `bundle exec rspec` here runs an integration
   suite against `../gem`. If a change to the gem regresses documented
   behaviour, this breaks.
3. **The gem author** — building and porting the harness has surfaced real
   bugs in the gem. The latest: a failure was logged before its data was
   validated, so a missing key raised from the log line.

## Run it

```bash
bundle install
bin/rails db:test:prepare
bundle exec rspec
```

Current state: **240 examples, 0 failures**, 96% line coverage.

The Gemfile path-pins `gem "servus", path: "../gem"`, so the demo always tests
against the in-tree source. A change in `../gem` takes effect here immediately.

## How to read this app

Each file opens with a header naming what it teaches. Read in this order — each
step builds on the last.

| # | File | What it teaches |
|---|---|---|
| 1 | `config/initializers/servus.rb` | Every config option and what it does. Registers the shared schema fragments. Start here — everything else assumes it. |
| 2 | `config/servus/errors.yml` | The error catalog: kinds, a custom kind, nested codes, messages, data schemas |
| 3 | `config/schemas/westeros.rb` | Reusable schema fragments, and why they live in `config/` rather than `app/` or `lib/` |
| 4 | `app/services/application_service.rb` | An abstract base, and `rescue_from` in both its forms |
| 5 | `app/guards/sufficient_gold_guard.rb` | A custom guard: `error`, `test?`, a message template with a data block |
| 6 | `app/guards/loyal_house_guard.rb` | A guard whose message comes from I18n |
| 7 | `app/services/treasury/transfer_gold/service.rb` | The flagship. Schemas with `$ref`, sibling-merge override, three guards, `failure!` with a short code, all three emission triggers, the `async` DSL |
| 8 | `app/services/ledger/record_entry/service.rb` | `lazily` resolvers, nested result data, a failure whose data the catalog validates |
| 9 | `app/services/ledger/stream_entries/service.rb` | `stream`, a `stream` schema, and failing before and during a stream |
| 10 | `app/services/citadel/summon_maester/service.rb` | `lazily` by a natural key and with an Array; `success(nil)` |
| 11 | `app/services/citadel/consult_records/service.rb` | No result schema and what that costs; a failure that names only a kind |
| 12 | `app/services/ravens/dispatch_message/service.rb` | A service built to be enqueued; `error!` |
| 13 | `app/events/gold_transferred_event.rb` | Payload schemas, multiple reactions, scheduling options, conditional reactions |
| 14 | `app/events/raven_requested_event.rb` | The pass-through reaction form, and `Event.emit` without a service |
| 15 | `app/events/large_transfer_event.rb` | Why an event's payload describes the event, not its reaction |
| 16 | `app/routers/raven_roster_router.rb` | Routing as an extension point, and invocation deduplication |
| 17 | `app/controllers/api_controller.rb` | One `rescue_from Servus::Failure` for every failure no action handles |
| 18 | `app/controllers/treasury/transfers_controller.rb` | `call_service` with handlers, and two services in one action |
| 19 | `app/controllers/citadel/records_controller.rb` | A different failure envelope: matching a kind, and a catch-all |
| 20 | `app/controllers/ledger/entries_controller.rb` | `stream_body` and `stream_sse` over the same service |
| 21 | `spec/spec_helper.rb` / `spec/rails_helper.rb` | The Rails-free / Rails-aware split, and wiring Servus's test helpers |
| 22 | `spec/support/*.rb` | Schema-registry isolation and the ActiveJob adapter tag |
| 23 | `spec/matchers/servus_matchers_spec.rb` | Every matcher and every chain; the example builders |
| 24 | `spec/integration/treasury_transfer_spec.rb` | One transfer, HTTP request to background reaction — the argument for the library |

## The four domains

Each owns a cluster of features, and each is deliberately asymmetric in one
respect so both shapes of a feature get covered.

| Domain | Models | Owns |
|---|---|---|
| **Treasury** | `Vault` | The flagship path. Full schema DSL, three guards, a custom kind, all emission triggers, `async`, `call_service` |
| **Ravens** | `Raven` | Reactions. Enqueued work, scheduling options, `error!` |
| **Ledger** | `LedgerEntry` | Records. `lazily`, nested `DataObject` access, catalog-validated failure data, streaming |
| **Citadel** | `House` | Edges. No result schema, custom error envelope, a message per locale, `success(nil)` |

## Feature coverage

| Feature | Demonstrated in | Proven by |
|---|---|---|
| `.call`, `success`, `failure`, `error!` | all services | `spec/services/**` |
| `Response`, `DataObject` nesting | `ledger/record_entry` | `spec/services/ledger/record_entry_spec.rb` |
| Lockdown (`.new` is private) | — | `spec/config/servus_config_spec.rb` |
| `rescue_from`, both forms | `application_service.rb` | `spec/services/treasury/transfer_gold_spec.rb` |
| `schema` DSL: arguments, result, failure, stream, payload | every service and event | `spec/services/**`, `spec/matchers/**` |
| Schema registry, `$ref`, sibling merge | `config/schemas/westeros.rb` | `spec/schemas/registry_spec.rb` |
| Every schema error class | — | `spec/schemas/registry_spec.rb` |
| Four built-in guards | `treasury/transfer_gold` | `spec/guards/builtin_guards_spec.rb` |
| Custom guards, both message forms | `app/guards/*` | `spec/guards/custom_guards_spec.rb` |
| `Guard.execute!` / `execute?` | — | `spec/guards/custom_guards_spec.rb` |
| `emits`, all triggers and builders | `treasury/transfer_gold` | `spec/events/emission_spec.rb` |
| Conditional and multiple emission | `treasury/transfer_gold` | `spec/events/emission_spec.rb` |
| `enqueue`, scheduling, conditions | `app/events/*` | `spec/events/reactions_spec.rb` |
| `Event.emit` / `.handle` | `raven_requested_event` | `spec/events/reactions_spec.rb` |
| Custom router, invocation dedup | `raven_roster_router.rb` | `spec/events/reactions_spec.rb` |
| `Bus.subscribe_all` | — | `spec/events/reactions_spec.rb` |
| `.call_async`, `async` DSL, named jobs | `treasury`, `ravens` | `spec/async/call_async_spec.rb` |
| `lazily`, all three shapes | `ledger`, `citadel` | `spec/services/**` |
| Error catalog: codes, groups, short codes | `config/servus/errors.yml` | `spec/services/**`, `spec/requests/**` |
| Kinds → HTTP status, a custom kind | `config/servus/errors.yml` | `spec/requests/treasury_transfers_spec.rb` |
| Messages: interpolated, per locale, from I18n | `config/servus/errors.yml`, `config/locales/en.yml` | `spec/requests/citadel_records_spec.rb` |
| Catalog data schemas | `ledger/record_entry` | `spec/services/ledger/record_entry_spec.rb` |
| `failure!`, a failure that names a kind | `treasury`, `citadel` | `spec/services/**` |
| `call_service`, `on.success`, `on.failure` | `app/controllers/*` | `spec/requests/**` |
| `Servus::Failure`, one answer for unhandled failures | `api_controller.rb` | `spec/requests/treasury_transfers_spec.rb` |
| Two services in one action | `treasury/transfers_controller.rb` | `spec/requests/treasury_transfers_spec.rb` |
| `stream`, `out.fail!`, `stream_validation` | `ledger/stream_entries` | `spec/requests/ledger_entries_spec.rb` |
| `stream_body`, `stream_sse`, `sse_events` | `ledger/entries_controller.rb` | `spec/requests/ledger_entries_spec.rb` |
| Strict catalog mode | — | `spec/config/servus_config_spec.rb` |
| Every config option | `config/initializers/servus.rb` | `spec/config/servus_config_spec.rb` |
| Every matcher and example builder | — | `spec/matchers/servus_matchers_spec.rb` |
| Logging and parameter filtering | — | `spec/logging/service_logging_spec.rb` |

## Generators

Not exercised by the suite, but available:

```bash
bin/rails g servus:install
bin/rails g servus:service treasury/settle_ledger vault_id:integer amount:integer
bin/rails g servus:event treasury/ledger_settled
bin/rails g servus:guard vault_unsealed
```

`servus:install` writes a starter `config/servus/errors.yml` and
`config/initializers/servus.rb`; this app already has both. The others honour
`config.services_dir`, `events_dir`, `guards_dir`, and `tests_dir`. Pass
`--no-docs` to skip the YARD and TODO scaffolding.

## Traps this app documents

Things that cost real time to work out, each explained where it bites:

| Trap | Where |
|---|---|
| The `async` DSL is undefined in development — `ActiveJob::Base` is lazily autoloaded, so the railtie's `on_load` hook has not fired when a service class body runs. Works in production and under RSpec, fails in console and runner. | `config/initializers/servus.rb` |
| Schema fragments must not live in an autoloaded path. Refs are strings, so nothing references the constant, so Zeitwerk never loads the file. | `config/schemas/westeros.rb` |
| `ensure_registered!` does not strip the `Event` suffix: `GoldTransferredEvent` infers `:gold_transferred_event`. | `app/events/gold_transferred_event.rb` |
| A generated `ServiceJob` constant is not a file — it only exists once its service has loaded. | `spec/async/call_async_spec.rb` |
| `call_async` silently eats a service argument named `queue`, `wait`, `wait_until`, `priority`, or `job_options`. | `spec/async/call_async_spec.rb` |
| `Guard#method_missing` falls through to `super` for falsey kwargs, so a nil argument raises `NameError`. | `app/guards/sufficient_gold_guard.rb` |
| A service returning nil instead of a `Response` fails inside `Servus::Call` with `undefined method 'failure?' for nil`, not in your service. | `spec/matchers/servus_matchers_spec.rb` |
| A failure with no catalog entry has its kind as its code, not `nil`. | `spec/requests/citadel_records_spec.rb` |
| `stream_sse` needs `ActionController::Live` included in the controller. | `app/controllers/ledger/entries_controller.rb` |
| `call_service(...).with(...)` on an async call must include the scheduling options. | `spec/matchers/servus_matchers_spec.rb` |
| The `:inline` adapter cannot schedule a future job, so any reaction with `wait:` needs `:test` plus `perform_enqueued_jobs`. | `spec/support/active_job.rb` |
| Event payloads are **not** parameter-filtered, unlike service arguments. | `spec/logging/service_logging_spec.rb` |

## What Servus needs, and what it does not

| Feature | Requires |
|---|---|
| Services, schemas, guards, `rescue_from`, the event bus | Plain Ruby |
| `.call_async`, the `async` DSL, **any event `enqueue`** | ActiveJob |
| `lazily` | ActiveRecord |
| `call_service`, `stream_body`, `stream_sse`, generators | Rails |

Event invocation is always asynchronous, so an Event class that
declares `enqueue` needs ActiveJob. Servus's core does not.
