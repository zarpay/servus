# Generators

Servus ships with Rails generators that set it up and scaffold services, events, and guards.

## `servus:install`

```bash
rails g servus:install
```

Creates:

```
config/servus/codes/codes.yml
config/initializers/servus.rb
```

`codes.yml` is an empty [code catalog](/features/code-catalog) with a commented example. The initializer lists the settings most applications change, all commented out. Every `decline` names the full code of an entry in the catalog, so a service that declines needs `codes.yml`.

## `servus:service`

Generates a service class and its spec.

```bash
rails g servus:service treasury/transfer_gold from_account to_account gold_dragons:integer

=> create  app/services/treasury/transfer_gold/service.rb
=> create  spec/services/treasury/transfer_gold/service_spec.rb
```

| Argument | Description |
| --- | --- |
| `name` | **Required.** The namespaced service name (e.g., `treasury/transfer_gold`) |
| `parameters` | Optional. The service's arguments, each `name` or `name:type` (e.g., `from_account gold_dragons:integer`) |

| Option | Description |
| --- | --- |
| `--no-docs` | Leave out the documentation comments and commented examples in generated files |

Each parameter becomes a required property of the generated arguments schema, and a `name:type` parameter gets that JSON Schema type. The service has no `initialize`: Servus builds it from the schema, with a private reader for each argument (see [Arguments](/core/service-objects#arguments)).

## `servus:event`

Generates an Event class and spec.

```bash
rails g servus:event gold_transferred

=> create  app/events/gold_transferred_event.rb
=> create  spec/events/gold_transferred_event_spec.rb
```

| Argument | Description |
| --- | --- |
| `name` | **Required.** The event name in snake_case, optionally namespaced (e.g., `gold_transferred`, `treasury/gold_transferred`) |

| Option | Description |
| --- | --- |
| `--no-docs` | Leave out the documentation comments and commented examples in generated files |

The generated class inherits from `Servus::Event` with a payload schema placeholder. The event name is inferred from the class name: `GoldTransferredEvent` is `:gold_transferred_event`.

## `servus:guard`

Generates a guard class and spec.

```bash
rails g servus:guard sufficient_balance

=> create  app/guards/sufficient_balance_guard.rb
=> create  spec/guards/sufficient_balance_guard_spec.rb
```

| Argument | Description |
| --- | --- |
| `name` | **Required.** The guard name in snake_case, optionally namespaced (e.g., `sufficient_balance`, `treasury/sufficient_balance`) |

| Option | Description |
| --- | --- |
| `--no-docs` | Leave out the documentation comments and commented examples in generated files |

The generated class inherits from `Servus::Guard` with a `schema arguments:` built from the parameters, an empty `verify`, and a comment showing the `decline` to call with a code from your [code catalog](/features/code-catalog). Services call it by name, as `SufficientBalanceGuard.enforce!(...)` or `SufficientBalanceGuard.passes?(...)`, and Rails autoloads it. See [Guards](/features/guards).

Parameters given as `name:type` go into the guard's schema. The generated spec sets each one with a `let` to `nil`, so with a typed parameter (`amount:integer`) the spec fails with `Servus::InvalidArgumentsError` until its `let`s are filled in. See [the generated guard spec](/reference/generators#servus-guard).

## Configuration

All generators respect the directory settings in `Servus.configure`. If you've changed `events_dir`, `guards_dir`, `services_dir`, or `tests_dir`, the generated file paths follow those settings. Specs mirror the source directory under `tests_dir`, without the leading `app/`. With the settings below, `rails g servus:guard sufficient_balance` writes `app/rules/sufficient_balance_guard.rb` and `test/rules/sufficient_balance_guard_spec.rb`:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.events_dir   = "app/domain_events"  # default: "app/events"
  config.guards_dir   = "app/rules"          # default: "app/guards"
  config.services_dir = "app/services"       # default: "app/services"
  config.tests_dir    = "test"               # default: "spec"
end
```

See [Configuration](/rails/configuration) for all available options.
