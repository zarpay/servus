# Generators

Servus ships with Rails generators that set it up and scaffold services, events, and guards.

## `servus:install`

```bash
rails g servus:install
```

Creates:

```
config/servus/errors.yml
config/initializers/servus.rb
```

`errors.yml` is an empty [error catalog](/features/error-catalog) with a commented example. The initializer lists the settings most applications change, all commented out. Every `failure` names the full code of an entry in the catalog, so a service that fails needs `errors.yml`.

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
| `parameters` | Optional. Keyword arguments for `initialize`, each `name` or `name:type` (e.g., `from_account gold_dragons:integer`) |

| Option | Description |
| --- | --- |
| `--no-docs` | Leave out the documentation comments and commented examples in generated files |

When parameters are provided, the generated service includes `initialize` with kwargs, instance variable assignments, and `attr_reader` declarations. Each parameter is required in the arguments schema, and a `name:type` parameter gets that JSON Schema type.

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
rails g servus:guard eligible_transfer

=> create  app/guards/eligible_transfer_guard.rb
=> create  spec/guards/eligible_transfer_guard_spec.rb
```

| Argument | Description |
| --- | --- |
| `name` | **Required.** The guard name in snake_case, optionally namespaced (e.g., `eligible_transfer`, `treasury/eligible_transfer`) |

| Option | Description |
| --- | --- |
| `--no-docs` | Leave out the documentation comments and commented examples in generated files |

The generated guard includes a commented-out `error` code to declare in your [error catalog](/features/error-catalog), with a block that returns the error's data, and a placeholder `test?` method. Until it names a code, it fails with `servus.guards.failed`. Loading it defines `enforce_eligible_transfer!` and `check_eligible_transfer?` on all services.

## Configuration

All generators respect the directory settings in `Servus.configure`. If you've changed `events_dir`, `guards_dir`, `services_dir`, or `tests_dir`, the generated file paths follow those settings. Specs mirror the source directory under `tests_dir`, without the leading `app/`. With the settings below, `rails g servus:guard eligible_transfer` writes `app/rules/eligible_transfer_guard.rb` and `test/rules/eligible_transfer_guard_spec.rb`:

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
