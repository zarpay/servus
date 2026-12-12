# Manifest

`Servus.manifest` describes everything Servus knows about an application: its services, events, guards and code catalog. It is plain data, ready for JSON, so a script, a test or a tool can read what services exist, what they take, what they emit and how they decline, without running them.

```ruby
manifest = Servus.manifest
manifest.keys # => [:services, :events, :guards, :codes]

manifest[:services].find { |service| service[:name] == "Treasury::TransferGold::Service" }
```

It describes the classes that are loaded. In Rails, eager load first (`Rails.application.eager_load!`), as the rake tasks below do. Anonymous classes, and classes that code reloading has replaced, are left out.

## Rake tasks

### `servus:manifest`

Prints the whole manifest as JSON:

```bash
rails servus:manifest > servus.json
```

### `servus:describe`

Describes one service, event or guard by its class name, or one catalog code, as YAML:

```bash
rails "servus:describe[GoldTransferredEvent]"
```

```yaml
---
name: gold_transferred_event
class: GoldTransferredEvent
schema:
  type: object
  required:
  - transferred
  properties:
    transferred:
      type: integer
enqueues:
- service: Ravens::SendReceipt::Service
  conditional: false
  queue: mailers
emitted_by:
- Treasury::TransferGold::Service
```

An event can also be named by its event name, as in `rails "servus:describe[gold_transferred_event]"`, and a code by its full code, as in `rails "servus:describe[treasury.insufficient_funds]"`. The quotes keep the shell from reading the brackets. A name Servus does not know ends the task with `Servus knows nothing named ...`.

## What it holds

### Services

One entry per service:

| Key | Value |
| --- | --- |
| `name` | The class name |
| `schemas` | Each schema the service declares, by type: `arguments`, `result`, `decline`, `stream`. The codes a service can decline with are in its `decline` schema's `code` enum, when it lists them |
| `rescue_from` | Each declaration: its `exceptions`, the `code` it uses, and `handled_by`, `:code` or `:block` |
| `emits` | Each event it emits: the `event`, `on` (`:complete`, `:decline` or `:error!`) and whether it is `conditional` |
| `lazily` | Each [lazy resolver](/features/lazy-resolvers): the class it `finds`, the key it finds `by`, and whether it is `optional` |
| `async` | The service's job: its `job` class name, `queue` and `priority`, or `nil` without ActiveJob. A job on ActiveJob's default queue shows its name, `"default"`. A queue chosen by a block of the app's own shows as `nil` |

```json
{
  "name": "Treasury::TransferGold::Service",
  "schemas": {
    "arguments": {
      "type": "object",
      "required": ["gold_dragons"],
      "properties": { "gold_dragons": { "type": "integer" } }
    }
  },
  "rescue_from": [
    { "exceptions": ["Timeout::Error"], "code": "treasury.ledger_unavailable", "handled_by": "code" }
  ],
  "emits": [
    { "event": "gold_transferred_event", "on": "complete", "conditional": false }
  ],
  "lazily": {},
  "async": { "job": "Treasury::TransferGold::ServiceJob", "queue": "default", "priority": null }
}
```

### Events

One entry per registered event:

| Key | Value |
| --- | --- |
| `name` | The event name |
| `class` | The Event class name |
| `schema` | The payload schema, or `nil` |
| `enqueues` | Each `enqueue`: the `service`, whether it is `conditional`, and its scheduling options |
| `emitted_by` | The services that declare `emits` for it |

### Guards

One entry per guard: its `name` and `schemas`.

### Codes

The [code catalog](/features/code-catalog): `kinds`, each kind with its status, and `codes`, one entry per code:

```json
{
  "code": "treasury.insufficient_funds",
  "kind": "unprocessable",
  "status": 422,
  "description": "The source account cannot cover the transfer.",
  "message": "Only %{available} gold dragons available",
  "data": {
    "type": "object",
    "required": ["available"],
    "properties": {
      "available": { "type": "integer" },
      "required": { "type": "integer" }
    }
  }
}
```
