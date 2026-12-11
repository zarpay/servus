# Servus demo

A Rails 8.1 application that uses every public feature of the
[`servus`](../gem) gem and proves each one with a spec. It lives in the
`zarpay/servus` repository beside [`gem/`](../gem) and [`site/`](../site); see
the [root README](../README.md) for the layout.

The app is not deployed anywhere. It exists to be read and to be run:

- **Read it** to see Servus used in context. Each file opens with a header
  that names the features it uses and explains the choices it makes.
- **Run its specs** to check the gem. The Gemfile pins
  `gem "servus", path: "../gem"`, so the suite always runs against the source
  in this repository, and a change in `../gem` takes effect here at once.

## Run it

```bash
cd demo
bundle install
bin/rails db:test:prepare
bundle exec rspec
```

The database is SQLite, kept under `storage/`. The suite reports line coverage
of `app/` and `lib/` when it finishes, in `coverage/`.

To use the app by hand:

```bash
bin/setup --skip-server   # installs gems and prepares the development database
bin/rails console
bin/rails server
```

## What is in the app

The app is set in Westeros. It has four models (`House`, `Vault`,
`LedgerEntry`, `Raven`) and five domains, each of which carries one part of
the gem:

| Domain | Carries |
|---|---|
| **Treasury** | The main path: schemas with `$ref`, guards, a custom kind, every `emits` trigger, `async`, `call_service` with handlers |
| **Ravens** | Background work: `call_async`, scheduling options, `error!`, reactions to events |
| **Ledger** | Records: `lazily`, nested result data, decline data the catalog checks, streaming |
| **Citadel** | Edges: no result schema, schema inheritance, its own envelope for declines, a message per locale, `complete(nil)` |
| **Iron Bank** | The code catalog in depth: nested groups, every source of a message, a `decline:` schema, composing services |

Beside the domains, four `Proving` namespaces go through one layer of the gem
at a time, in every form it takes:

| Namespace | Goes through |
|---|---|
| `Proving::Services` | Arguments from the schema, outcomes, `rescue_from`, `lazily`, streams, transactions and composition |
| `Proving::Http` | The controller layer through real routes: every kind's status, handlers, strong params, `default_context`, streaming |
| `Proving::Async` | Events, routers, generated jobs, retries, and the context that work carries from a request into its jobs |
| `Proving::Tooling` | Guards, config settings, log lines, notifications, the manifest, generators, boot and reload, the RuboCop plugin, the test helpers |

## Where to start reading

| File | What it shows |
|---|---|
| `config/initializers/servus.rb` | The settings this app changes, and where the shared schema fragments are registered |
| `config/servus/codes/*.yml` | The code catalog, one file per domain: kinds, custom kinds, nested groups, messages, data schemas |
| `config/locales/*.yml` | Messages for catalog codes from I18n, in English and Spanish |
| `config/schemas/westeros.rb` | The schema fragments services refer to with `$ref` |
| `app/services/application_service.rb` | The base every service inherits, and `rescue_from` in each of its forms |
| `app/services/treasury/transfer_gold/service.rb` | The fullest service: schemas, a guard, declines, events and `async` together |
| `app/guards/sufficient_gold_guard.rb` | A guard: `schema arguments:`, `verify`, `enforce!` and `passes?` |
| `app/events/gold_transferred_event.rb` | An event: its payload schema and the reactions it enqueues |
| `app/routers/raven_roster_router.rb` | A custom router |
| `app/controllers/api_controller.rb` | One `rescue_from Servus::Error` for every decline no action handles |
| `app/controllers/treasury/transfers_controller.rb` | `call_service` with handlers by code and by group |
| `spec/integration/treasury_transfer_spec.rb` | One transfer, from the HTTP request to the background reaction |

Rake tasks under `lib/tasks/` call services and emit events from outside a
request, and `bin/rails schemas:export` prints every schema the app declares
as JSON.

## The specs

| Directory | Covers |
|---|---|
| `spec/services`, `spec/guards`, `spec/schemas`, `spec/streaming` | Services, guards, the schema registry and streams |
| `spec/codes`, `spec/errors` | The code catalog, reasons and messages; the exceptions Servus raises and `rescue_from` |
| `spec/events`, `spec/async` | Events, routers and `call_async` |
| `spec/requests`, `spec/integration` | Controllers, through real requests |
| `spec/config`, `spec/logging`, `spec/instrumentation`, `spec/generators`, `spec/matchers` | Settings, log lines, notifications, generators and the test helpers |
| `spec/proving`, `spec/services/proving`, `spec/requests/proving_http` | The `Proving` namespaces |

`spec/rails_helper.rb` loads Servus's test helpers with
`require "servus/testing"`. The helpers under `spec/support/` isolate the
schema registry, choose the ActiveJob adapter for an example, and run rake
tasks. A few specs under `spec/proving/tooling` copy the app to a temporary
directory and run `bin/rails` there, to generate files and to boot in another
environment without touching this one.

## Feature coverage

[`COVERAGE.md`](COVERAGE.md) lists every public feature of Servus in every
form it takes: each option of each DSL method, each config setting, each
matcher. Every row names the file in this app that uses the feature and the
spec example that proves it. `spec/coverage_matrix_spec.rb` fails if a file
named there does not exist.
