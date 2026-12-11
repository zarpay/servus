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
   bugs in the gem. The latest: a decline was logged before its data was
   validated, so a missing key raised from the log line.

## Run it

```bash
bundle install
bin/rails db:test:prepare
bundle exec rspec
```

Current state: **762 examples, 0 failures**, 100% line coverage.

The Gemfile path-pins `gem "servus", path: "../gem"`, so the demo always tests
against the in-tree source. A change in `../gem` takes effect here immediately.

## How to read this app

Each file opens with a header naming what it teaches. Read in this order — each
step builds on the last.

**Setup**

| File | What it teaches |
|---|---|
| `config/initializers/servus.rb` | Every config option and what it does. Registers the shared schema fragments. Start here. |
| `config/servus/codes/*.yml` | The code catalog, split by domain: kinds, a custom kind, a changed default, nested codes, messages, data schemas |
| `config/locales/en.yml`, `es.yml` | Messages from I18n, for guards and for catalog codes |
| `config/schemas/westeros.rb` | Reusable schema fragments, and why they live in `config/` |
| `app/services/application_service.rb` | An abstract base, and `rescue_from` by code, by kind and with a block |

**Guards**

| File | What it teaches |
|---|---|
| `app/guards/sufficient_gold_guard.rb` | The whole API: `initialize`, `verify`, `decline` with a code and data, `enforce!` and `passes?` |
| `app/guards/loyal_house_guard.rb` | A message from I18n; one guard enforced by one service and checked by another |
| `app/guards/sponsor_can_cover_guard.rb` | A message per locale; enforced from a private method |
| `app/guards/quorum_guard.rb` | Two arguments, and data computed in `verify` |
| `app/guards/ledger/unsealed_vault_guard.rb` | A namespaced guard, named in full, with a full code and no data |
| `app/guards/citadel/recorded_sigil_guard.rb` | A plain message |

**Services**

| File | What it teaches |
|---|---|
| `app/services/treasury/transfer_gold/service.rb` | The flagship. Schemas with `$ref`, sibling override, a guard and `decline` from private methods, every emission trigger and condition, the `async` DSL |
| `app/services/treasury/open_vault/service.rb` | Guards and plain `decline`s side by side, from `call` and from a private method |
| `app/services/ledger/record_entry/service.rb` | `lazily`, nested result data, a decline whose data the catalog validates |
| `app/services/ledger/seal_vault/service.rb` | More shapes of guard and resolver; a bare `complete` |
| `app/services/ledger/stream_entries/service.rb` | `stream`, a `stream` schema, declining before and during a stream |
| `app/services/citadel/archive_service.rb` | An abstract base that shares a schema; its two subclasses override and inherit it |
| `app/services/citadel/assess_standing/service.rb` | Guards as questions: `passes?` |
| `app/services/citadel/count_ravens/service.rb` | A service that declares nothing |
| `app/services/citadel/summon_maester/service.rb` | `lazily` by a natural key and with an Array; `complete(nil)` |
| `app/services/citadel/consult_records/service.rb` | No result schema and what that costs; a decline that names only a kind |
| `app/services/iron_bank/loans/request/service.rb` | Codes from a nested group, every source of a message, a service-level decline schema |
| `app/services/iron_bank/collect_debt/service.rb` | One service made of two others, with `Response#then` |
| `app/services/iron_bank/terms/service.rb` | A service that takes no arguments |
| `app/services/ravens/dispatch_message/service.rb` | A service built to be enqueued; `error!` |
| `app/services/ravens/courier_service.rb`, `broadcast_decree/service.rb` | `call_async` in app code, with `async` settings inherited from a base |

**Events**

| File | What it teaches |
|---|---|
| `app/events/gold_transferred_event.rb` | Payload schemas, multiple reactions, scheduling options, conditional reactions |
| `app/events/raven_requested_event.rb` | The pass-through reaction, and `Event.emit` without a service |
| `app/events/large_transfer_event.rb` | Why an event's payload describes the event, not its reaction |
| `app/events/decree_broadcast_event.rb`, `urgent_decree_event.rb`, `decree_unheard_event.rb` | The remaining `enqueue` options, and a payload the enricher stamps |
| `app/routers/raven_roster_router.rb`, `decree_digest_router.rb` | Routing as an extension point, deduplication, a router that schedules |
| `app/jobs/audit_vaults_job.rb`, `lib/tasks/*.rake` | `Event.emit` and `call_async` from a job and from rake |

**Controllers**

| File | What it teaches |
|---|---|
| `app/controllers/api_controller.rb` | One `rescue_from Servus::Error` for every decline no action handles |
| `app/controllers/treasury/transfers_controller.rb` | `call_service` with handlers by code and by group, a per-kind `rescue_from`, two services in one action |
| `app/controllers/treasury/payments_controller.rb` | `respond_to` in handlers, and a format with no branch |
| `app/controllers/citadel/records_controller.rb` | A different decline envelope: matching a kind, and a catch-all |
| `app/controllers/citadel/summons_controller.rb` | `handle_response` for a response the action already has |
| `app/controllers/citadel/houses_controller.rb` | No `rescue_from` at all: Rails answers with the kind's status |
| `app/controllers/ledger/postings_controller.rb` | An optional step, what a handler returns, and what ends an action |
| `app/controllers/ledger/entries_controller.rb` | `stream_body` and `stream_sse` over the same service |
| `app/controllers/iron_bank/loans_controller.rb` | What `call_service` accepts as arguments; one handler for several names |

**Specs**

| File | What it teaches |
|---|---|
| `spec/spec_helper.rb` / `spec/rails_helper.rb` | The Rails-free / Rails-aware split, and wiring Servus's test helpers |
| `spec/support/*.rb` | Schema-registry isolation, the ActiveJob adapter tag, rake tasks |
| `spec/matchers/servus_matchers_spec.rb` | Every matcher and every chain; the example builders |
| `spec/integration/treasury_transfer_spec.rb` | One transfer, HTTP request to background reaction — the argument for the library |

## The five domains

| Domain | Models | Owns |
|---|---|---|
| **Treasury** | `Vault` | The flagship path. Full schema DSL, guards, a custom kind, all emission triggers, `async`, `call_service` |
| **Ravens** | `Raven` | Reactions. Enqueued work, scheduling options, `error!`, `call_async` from app code |
| **Ledger** | `LedgerEntry` | Records. `lazily`, nested `DataObject` access, catalog-validated decline data, streaming |
| **Citadel** | `House` | Edges. No result schema, schema inheritance, its own envelope for declines, a message per locale, `complete(nil)` |
| **Iron Bank** | — | The code catalog in depth. Nested groups, relative codes, message precedence, composition |

## Feature coverage

[`COVERAGE.md`](COVERAGE.md) lists every public feature of Servus in every
form it takes: each option of each DSL method, each config setting, each
matcher. Every row names the file in this app that uses it and the spec
example that proves it. It has 480 rows, and the demo is complete when none
is missing either cell.

## Generators

Not exercised by the suite, but available:

```bash
bin/rails g servus:install
bin/rails g servus:service treasury/settle_ledger vault_id:integer amount:integer
bin/rails g servus:event treasury/ledger_settled
bin/rails g servus:guard vault_unsealed
```

`servus:install` writes a starter `config/servus/codes/codes.yml` and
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
| A service returning nil instead of a `Response` fails inside `Servus::Call` with `undefined method 'declined?' for nil`, not in your service. | `spec/matchers/servus_matchers_spec.rb` |
| A decline with no catalog entry has its kind as its code, not `nil`. | `spec/requests/citadel_records_spec.rb` |
| `stream_sse` needs `ActionController::Live` included in the controller. | `app/controllers/ledger/entries_controller.rb` |
| `enqueue ..., wait_until:` on an Event class is read once, when the class loads, so it names one fixed moment. Schedule from a router instead. | `app/routers/decree_digest_router.rb` |
| `event_payload_enricher` is given a `Servus::Reason`, not a Hash, for a default decline payload. | `config/initializers/servus.rb` |
| A catalog message that interpolates a key its data schema does not require raises when the message is read, not when the decline is built. | `spec/errors/message_spec.rb` |
| A required `lazily` argument that is nil raises Lazily's own `NotFoundError`, which `rescue_from ActiveRecord::RecordNotFound` does not catch. | `app/services/citadel/archive_service.rb` |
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
