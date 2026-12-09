# Autoloading

Servus relies on Rails autoloading for services and uses its Railtie to eager-load guards and Event classes. No manual `require` statements needed.

## Services

Services follow standard Rails autoloading — the file path maps to the constant:

```
app/services/treasury/transfer_gold/service.rb  →  Treasury::TransferGold::Service
app/services/ravens/dispatch_message/service.rb  →  Ravens::DispatchMessage::Service
```

Support classes inside the namespace also autoload:

```
app/services/treasury/transfer_gold/support/balance_snapshot.rb  →  Treasury::TransferGold::Support::BalanceSnapshot
```

## Guards

The Railtie requires every `*_guard.rb` file under the configured `guards_dir` (default: `app/guards`) at boot, and again after each code reload in development:

```
app/guards/eligible_transfer_guard.rb  →  EligibleTransferGuard
app/guards/sufficient_balance_guard.rb →  SufficientBalanceGuard
```

Guards must follow the `*_guard.rb` naming convention to be discovered. Loading a guard is what defines its `enforce_*!` and `check_*?` methods.

## Event classes

The Railtie requires every `*_event.rb` file under the configured `events_dir` (default: `app/events`), at boot and after each reload. In development, the event bus is cleared first so a reloaded class registers its name again. After loading, the Railtie calls `ensure_registered!` on each Event subclass to infer event names from classes that didn't set one explicitly:

```
app/events/gold_transferred_event.rb  →  GoldTransferredEvent  (event name: :gold_transferred_event)
app/events/message_dispatched_event.rb →  MessageDispatchedEvent (event name: :message_dispatched_event)
```

## Railtie extensions

The Railtie also wires up additional features when their dependencies are available:

| Extension | Loads when | What it adds |
| --- | --- | --- |
| Controllers | `ActionController` loads | `call_service`, `stream_body` and `stream_sse` on all controllers |
| Error catalog | Every boot, and on reload in development | Reads `config/servus/errors.yml` (or `config.errors_path`), watches the files it matched for changes, and tells Rails the HTTP status of each `Servus::Failure` and of `Servus::InvalidArgumentsError` |
| Async execution | `ActiveJob` loads | `.call_async`, `.set` and `async` on all services, which event `enqueue` declarations use |
| Lazy resolvers | `ActiveRecord` loads | `lazily` DSL on all services |

These are loaded via `ActiveSupport.on_load`, so each activates when its Rails component is first loaded, not when the application boots.

::: warning `async` in development
Rails loads `ActiveJob::Base` lazily. In development, with eager loading off, a service whose class body calls `async do ... end` can load before anything has touched ActiveJob, and fails with `undefined method 'async'`. Load ActiveJob at the top of the initializer so every environment behaves the same:

```ruby
# config/initializers/servus.rb
require "active_job/base"
```
:::

::: warning Events depend on ActiveJob
Event invocation always enqueues, so an Event class that declares `enqueue` needs ActiveJob. Without it, emitting the event raises `Servus::Events::Errors::AsyncBackendMissingError`. Servus's core — services, schemas, guards, and the bus itself — works without ActiveJob; only `enqueue` declarations require it.
:::
