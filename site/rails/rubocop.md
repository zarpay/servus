# RuboCop Plugin

Servus ships a RuboCop plugin with three cops. They catch, as the code is written, mistakes that otherwise only show up when that path runs.

```yaml
# .rubocop.yml
plugins:
  - servus:
      require_path: rubocop/servus
```

The plugin lives in the `servus` gem and is loaded by RuboCop only, never by your app. It needs RuboCop 1.72 or later.

| Cop | Enabled | Catches |
| --- | --- | --- |
| [`Servus/KnownCode`](#servus-knowncode) | yes | A code that is not in the code catalog |
| [`Servus/NoInitialize`](#servus-noinitialize) | yes | An `initialize` in a service or guard |
| [`Servus/UncheckedResponse`](#servus-uncheckedresponse) | no | A service's `data` read without checking `completed?` |

## Servus/KnownCode

Every code a service, controller or spec names must be in the [code catalog](/features/code-catalog). A misspelt code otherwise raises only when that decline happens.

```ruby
# bad: the catalog has treasury.insufficient_funds
decline(:"treasury.insufficent_funds")
#        ^ `treasury.insufficent_funds` is not a code in the code catalog.
#          Did you mean `treasury.insufficient_funds`?

# good
decline(:"treasury.insufficient_funds")
```

| Where | Takes |
| --- | --- |
| `decline`, `error!`, `rescue_from ... use:`, `servus_declined_response` | a full code |
| a controller's `on.decline`, `be_declined`, `raise_service_error` | a full code or a group |

Only names written as symbols are checked. The cop reads the catalog's YAML files itself, without loading Servus or your app. With no catalog file at `CatalogPaths`, it checks nothing.

```yaml
Servus/KnownCode:
  # The same files as config.codes_path, relative to the project root.
  CatalogPaths:
    - 'config/servus/codes/**/*.yml'
```

## Servus/NoInitialize

A service or guard declares its arguments in `schema arguments:`, and Servus builds `initialize` from it. A handwritten one raises `Servus::InitializerDefinedError` on the first call; the cop reports it before then.

```ruby
# bad
class Treasury::Open::Service < ApplicationService
  def initialize(house:)
    @house = house
  end
end

# good
class Treasury::Open::Service < ApplicationService
  schema arguments: {
    type: "object",
    required: %w[house],
    properties: { house: { type: "string" } }
  }
end
```

A class counts as a service or guard when its superclass is in `BaseClasses`, or is named `Service` (as in `Treasury::Open::Service`). A plain class inside a service's namespace keeps its `initialize`.

```yaml
Servus/NoInitialize:
  BaseClasses:
    - Servus::Base
    - Servus::Guard
    - ApplicationService
    - ApplicationGuard
```

## Servus/UncheckedResponse

A declined response has no data, so `data` read straight off a call is `nil` when the service declines, and the failure shows up somewhere else.

```ruby
# bad
vault = Treasury::Open::Service.call(house:).data.vault

# good
result = Treasury::Open::Service.call(house:)
return result unless result.completed?

vault = result.data.vault
```

It is off by default: a service that cannot decline is read this way safely, and specs often do. Turn it on for `app/`:

```yaml
Servus/UncheckedResponse:
  Enabled: true
  Include:
    - 'app/**/*.rb'
  # A call's receiver must match this to count as a service.
  ServicePattern: 'Service\z'
```
