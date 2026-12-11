# Autoloading

Servus relies on Rails autoloading for services and guards, and uses its Railtie to eager-load Event classes. No manual `require` statements needed.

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

Guards autoload like services. Rails treats `app/guards` as an autoload root, as it does every directory under `app/`, so the file path maps to the constant:

```
app/guards/sufficient_balance_guard.rb   →  SufficientBalanceGuard
app/guards/treasury/open_account_guard.rb →  Treasury::OpenAccountGuard
```

A service names the guard it uses, as `SufficientBalanceGuard.enforce!(...)`, and that reference loads it. Nothing needs to load guards up front. `config.guards_dir` is only where [`rails g servus:guard`](/rails/generators#servus-guard) writes them; a `guards_dir` outside `app/` needs adding to `config.autoload_paths`, as any directory of your own does.

## Event classes

The Railtie requires every `*_event.rb` file under the configured `events_dir` (default: `app/events`), at boot and after each reload. On a reload, in any environment that reloads, the event bus is cleared first, and every loaded Event class registers its name again. A class that didn't set a name gets one inferred from the class. Registering is safe to repeat, so the console's `reload!`, which prepares the app twice, leaves every event registered:

```
app/events/gold_transferred_event.rb  →  GoldTransferredEvent  (event name: :gold_transferred_event)
app/events/message_dispatched_event.rb →  MessageDispatchedEvent (event name: :message_dispatched_event)
```

## Railtie extensions

The Railtie also wires up additional features when their dependencies are available:

| Extension | Loads when | What it adds |
| --- | --- | --- |
| Controllers | `ActionController` loads | `call_service`, `stream_body` and `stream_sse` on all controllers |
| Code catalog | Every boot, and on reload in development | Reads the files under `config/servus/codes/` (or `config.codes_path`), watches the files it matched for changes, and tells Rails the HTTP status of each `Servus::Error` and of `Servus::InvalidArgumentsError` |
| Async execution | `ActiveJob` loads | `.call_async`, `.set` and `async` on all services, which event `enqueue` declarations use |
| Lazy resolvers | `ActiveRecord` loads | `lazily` DSL on all services |

These are loaded via `ActiveSupport.on_load`, so each activates when its Rails component is loaded. Servus loads `ActiveJob::Base` itself once your initializers have run, so `async do ... end` in a service's class body works in every environment, development included.

::: warning Events depend on ActiveJob
Event invocation always enqueues, so an Event class that declares `enqueue` needs ActiveJob. Without it, emitting the event raises `Servus::Events::Errors::AsyncBackendMissingError`. Servus's core — services, schemas, guards, and the bus itself — works without ActiveJob; only `enqueue` declarations require it.
:::
