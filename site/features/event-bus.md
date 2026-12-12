# Events

Services can emit events that trigger follow-up work without absorbing every downstream concern into the `call` method. One completed transfer can notify a ledger, send a receipt, and update analytics — without the transfer service knowing any of that exists.

## Emitting events

Declare events with the `emits` DSL. The framework fires them automatically after [result validation](/core/call-chain#_5-validate-the-result):

```ruby
class Treasury::TransferGold::Service < Servus::Base
  emits :gold_transferred_event, on: :complete
  emits :transfer_declined_event, on: :decline
  emits :transfer_error_event, on: :error!

  def call
    from_account.withdraw!(gold_dragons)
    to_account.deposit!(gold_dragons)

    complete(
      transferred: gold_dragons,
      from_balance: from_account.balance,
      to_balance: to_account.balance
    )
  end
end
```

### Default payloads

| Trigger | Payload |
| --- | --- |
| `:complete` | `result.data` — the hash you passed to `complete(...)` |
| `:decline` | `result.reason` — the [`Servus::Reason`](/features/error-handling) |
| `:error!` | `result.reason` — emitted before the exception is raised |

A payload is handed to jobs as well as subscribers, so keep it to values ActiveJob can serialize. Prefer ids to records: a record may be deleted before the job runs.

### Custom payloads

Override the default payload with a block:

```ruby
emits :gold_transferred_event, on: :complete do |result|
  {
    from: result.data.from_balance,
    to: result.data.to_balance,
    amount: result.data.transferred
  }
end
```

Or a method reference:

```ruby
emits :gold_transferred_event, on: :complete, with: :transfer_payload

private

def transfer_payload(result)
  {
    from: result.data.from_balance,
    to: result.data.to_balance,
    amount: result.data.transferred
  }
end
```

### Multiple events per trigger

A trigger holds a list, not a single event. Declare `emits` as many times as you
need on the same trigger — each one fires in declaration order, and each gets
its own payload:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  emits :gold_transferred_event, on: :complete

  emits :ledger_entry_recorded_event, on: :complete do |result|
    { amount: result.data.transferred, balance: result.data.from_balance }
  end

  emits :vault_audited_event, on: :complete, with: :audit_payload

  private

  def audit_payload(result)
    { vault: from_account.vault_id, moved: result.data.transferred }
  end
end
```

The payloads are independent — the default (`result.data`), a block, and a
method reference can all appear on the same trigger. One failing schema stops
the whole emission sequence, since validation happens per event as it fires.

Reach for this when a single outcome genuinely concerns several unrelated
domains and you want each to receive a payload shaped for it. When several
reactions want the *same* payload, prefer one event with multiple `enqueue`
declarations on its Event class — that keeps the fan-out in the event layer
where subscribers can be added without touching the service.

To make same-trigger events mutually exclusive rather than sequential, put a
condition on each — see below.

### Conditional emission

Use `if:` or `unless:` to gate whether an event fires at runtime. When the condition is not met, the event is completely skipped — no payload is built, no validation runs, and nothing reaches the bus.

Both options accept a **lambda/proc** or a **method reference** (Symbol). The condition always receives the `result` object, giving it access to `result.data`, `result.reason`, `result.completed?`, and `result.declined?`.

::: info Conditions vs payload builders
The `&block` position on `emits` is already taken by the payload builder. Conditions must be passed as `if:` or `unless:` options — a proc/lambda or a Symbol naming a private instance method.
:::

#### `if:` with a lambda

The event fires only when the lambda returns a truthy value:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  # Only notify the Iron Bank for large transfers
  emits :large_transfer_event, on: :complete, if: ->(result) { result.data.transferred > 100 }

  def call
    from_account.withdraw!(gold_dragons)
    to_account.deposit!(gold_dragons)
    complete(transferred: gold_dragons, from_balance: from_account.balance, to_balance: to_account.balance)
  end
end
```

#### `unless:` with a lambda

The event fires only when the lambda returns a falsy value:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  # Skip the standard receipt for large transfers (they get a different event)
  emits :standard_transfer_event, on: :complete, unless: ->(result) { result.data.transferred > 100 }

  def call
    # ...
  end
end
```

#### `if:` with a method reference

Pass a Symbol to call a private instance method. The method receives the same `result` object:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  emits :vip_transfer_event, on: :complete, if: :vip_sender?

  def call
    from_account.withdraw!(gold_dragons)
    to_account.deposit!(gold_dragons)
    complete(transferred: gold_dragons, account_tier: from_account.tier)
  end

  private

  def vip_sender?(result)
    result.data.account_tier == :vip
  end
end
```

#### `unless:` with a method reference

```ruby
class Treasury::TransferGold::Service < Servus::Base
  emits :transfer_declined_event, on: :decline, unless: :suspended_account?

  def call
    # ...
  end

  private

  def suspended_account?(result)
    result.reason.matches?(:"treasury.account_suspended")
  end
end
```

#### Combining `if:` and `unless:`

Both conditions must pass for the event to emit. If either blocks, the event is skipped:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  emits :audit_transfer_event, on: :complete,
    if: ->(result) { result.data.transferred > 50 },
    unless: :internal_transfer?

  def call
    # ...
  end

  private

  def internal_transfer?(result)
    to_account.internal?
  end
end
```

::: tip Emission vs invocation conditions
`if:`/`unless:` on `emits` gate the **event itself** — when the condition fails, the event never enters the bus and no handlers run.

The `if:`/`unless:` on `enqueue` (inside an Event class) gate a **specific handler** — the event fires and reaches the bus, but only matching handlers are invoked. Use emission conditions when the entire event is irrelevant; use invocation conditions when only some handlers should react.
:::

## Handling events

A service can emit events without knowing or caring whether anything is listening. The service's job ends when the event fires — it has no dependency on what happens next.

When you want to react to an event, you create an Event class. An Event class subscribes to a single event name and declares which services to invoke when that event fires. It inherits from `Servus::Event`, takes its name from the class name (or from `event_name`), and uses `enqueue` to wire up each response. The Event class's job is purely coordination — it maps the event payload to service arguments and routes the resulting jobs. No business logic belongs here.

Generate one with the Rails generator:

```bash
rails g servus:event gold_transferred

=> create app/events/gold_transferred_event.rb
=> create spec/events/gold_transferred_event_spec.rb
```

Then declare what services should react to the event:

```ruby
# app/events/gold_transferred_event.rb
class GoldTransferredEvent < Servus::Event
  # event name inferred as :gold_transferred_event from class name

  enqueue Ledger::RecordEntry::Service do |payload|
    { amount: payload[:transferred] }
  end

  enqueue Ravens::SendReceipt::Service do |payload|
    { amount: payload[:transferred], from: payload[:from_balance] }
  end
end
```

Each `enqueue` block maps the event payload to the service's keyword arguments. A single Event class can enqueue multiple services — they all react to the same event. If no block is given, the full payload is passed through as params.

A decline's default payload reaches the block, and `if:` / `unless:`, as the `Servus::Reason` itself. Read it with `payload.code` and `payload.data`, and give the `enqueue` a block that returns the service's arguments. Without one, the emit raises `Servus::Events::Errors::InvalidArgumentsError`.

### Everything is enqueued

Services declared with `enqueue` are always enqueued through ActiveJob. There is no inline option.

```ruby
enqueue Ravens::SendReceipt::Service do |payload|
  { amount: payload[:transferred] }
end

# Route to a queue
enqueue Ravens::SendReceipt::Service, queue: :mailers do |payload|
  { amount: payload[:transferred] }
end

# Delay it
enqueue Ravens::SendReceipt::Service, wait: 5.minutes do |payload|
  { amount: payload[:transferred] }
end
```

`queue:`, `wait:`, `wait_until:`, and `priority:` schedule the job, as [`set`](/features/async-execution#scheduling-one-call) does for one `call_async`. `if:` and `unless:` gate the invocation, as below. Any other option raises `ArgumentError` when the Event class loads, so a mistyped option fails on deploy rather than on the first emit.

Running a reaction inline would put its latency and its failures back into the emitting service — an exception in a follow-up would propagate through a service that already completed, and its caller would never receive the result. That is the coupling events exist to remove, which is why the choice is gone rather than merely discouraged.

::: warning Events require ActiveJob
Because invocation always enqueues, an Event class that declares `enqueue` needs ActiveJob loaded. In Rails that is automatic. Elsewhere, emitting an event with a declaration raises `Servus::Events::Errors::AsyncBackendMissingError`. Servus's core — services, schemas, guards, and the bus itself — works without it.
:::

### Conditional invocation

Invocations can be gated with `if:` or `unless:` lambdas that receive the event payload, and its [metadata](#metadata) when they take a second argument. The service is only invoked when the condition passes:

```ruby
# Only when the transfer exceeds 100 gold dragons
enqueue Ravens::DispatchMessage::Service, if: ->(p) { p[:transferred] > 100 } do |payload|
  {
    message: "Large transfer of #{payload[:transferred]} gold dragons completed",
    destination: :iron_bank
  }
end

# Only when the transfer does NOT exceed 100 gold dragons
enqueue Ravens::DispatchMessage::Service, unless: ->(p) { p[:transferred] > 100 } do |payload|
  {
    message: "Transfer of #{payload[:transferred]} gold dragons completed",
    destination: :iron_bank
  }
end
```

## Payload schema validation

Event classes can define a JSON Schema to validate event payloads. Payload validation runs on both emission paths — the `emits` DSL and `Event.emit`. When a payload doesn't match the Event's schema, Servus raises `Servus::InvalidEventError` (a `Servus::ValidationError`) before any invocations run.

```ruby
class GoldTransferredEvent < Servus::Event
  schema payload: {
    type: "object",
    required: ["transferred", "from_balance", "to_balance"],
    properties: {
      transferred: { type: "number" },
      from_balance: { type: "number" },
      to_balance: { type: "number" }
    }
  }

  enqueue Ledger::RecordEntry::Service do |payload|
    { amount: payload[:transferred] }
  end
end
```

### Requiring a schema on every event

Schemas are optional by default — an event with no schema emits unvalidated. To
make that impossible, turn on enforcement:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.require_event_payload_schema = true
end
```

With the flag on, emitting an event whose Event class declares no `schema
payload:` raises `SchemaRequiredError`. So does emitting a name with **no Event
class registered at all** — that's the case where a payload cannot be validated
by anything, so it's the one the flag most needs to catch.

::: warning The Event class must be loaded
Enforcement resolves the event name through the registry. Rails' railtie loads
`app/events/**/*_event.rb` at boot and registers each class under the name
inferred from its class name, so following that naming convention is enough.
An Event class in a file that doesn't match will look unregistered and trip the
raise even though it has a perfectly good schema. Outside Rails nothing infers
the name: require the file, and name the class with `event_name :gold_transferred_event`.
:::

## Metadata

Servus records what every event needs to say the same way, beside its payload: when it happened, what caused it and who was acting. The payload holds only what the event is about.

Each emission has a `Servus::Events::Metadata`:

| Member | Value |
| --- | --- |
| `id` | This emission's own id |
| `name` | The event name, a symbol |
| `occurred_at` | When it was emitted, in UTC |
| `correlation_id` | The correlation of the code that emitted it (see [Context](/features/context)) |
| `causation_id` | The call that emitted it, or the call or event that enqueued the job it was emitted in |
| `actor` | The actor from [`Servus.with_context`](/features/context#servus-with-context) |
| `attributes` | The attributes from `Servus.with_context` |
| `service` | The name of the service that emitted it, or `nil` for `SomeEvent.emit` |

Subscribers get the metadata as a third argument (see [Subscribing](#subscribing)). It is taken when the event is emitted, in the emitter's context. The payload schema never sees it.

An `enqueue` block, and its `if:` and `unless:` conditions, take the metadata as a second argument when they name one:

```ruby
enqueue Ledger::RecordEntry::Service, unless: ->(_payload, metadata) { metadata.actor.nil? } do |payload, metadata|
  { transfer_id: payload[:transfer_id], by: metadata.actor, at: metadata.occurred_at }
end
```

A [router](/rails/configuration) of your own is given it too: `resolve(event_name, payload, metadata)`.

To say who is acting, set it once with [`Servus.with_context`](/features/context) rather than in each payload:

```ruby
Servus.with_context(actor: "gid://treasury/User/7", tenant: "acme") do
  Treasury::TransferGold::Service.call(**transfer_params)
end
# Every event the transfer emits has metadata.actor "gid://treasury/User/7"
# and metadata.attributes { tenant: "acme" }.
```

## Subscribing

Every event is published through `ActiveSupport::Notifications` as `servus.events.<event name>`, inside an `emit.servus` notification (see [Instrumentation](/features/instrumentation#emit-servus)). Both carry the event payload's own keys, plus a `metadata` key, so a payload may not have a `metadata` key of its own (emitting one raises `ArgumentError`). A decline's default payload, a `Servus::Reason`, is published as its `to_h`.

### Subscribe to all Servus events

`Bus.subscribe_all` yields every event with its name, payload and [metadata](#metadata):

```ruby
Servus::Events::Bus.subscribe_all do |event_name, payload, metadata|
  ForwardEventJob.perform_later(
    event: event_name.to_s,
    payload: payload.as_json,
    metadata: metadata.to_h.as_json
  )
end
```

A subscriber that raises does not reach the code that emitted the event. Its error is logged as `Servus event subscriber raised ArgumentError: …` and reported through ActiveSupport's error reporter (`Rails.error`) with the source `"servus.events"`, so an error tracker subscribed there sees it. The other subscribers still run.

`subscribe_all` returns the subscription, for unsubscribing:

```ruby
subscription = Servus::Events::Bus.subscribe_all { |event_name, payload, metadata| ... }
ActiveSupport::Notifications.unsubscribe(subscription)
```

### Subscribe to a specific event

For one event, subscribe to its notification directly:

```ruby
ActiveSupport::Notifications.subscribe("servus.events.gold_transferred_event") do |event|
  StatsD.increment("transfers.completed")
  StatsD.measure("transfers.amount", event.payload[:transferred])
  Rails.logger.info("transfer #{event.payload[:metadata].correlation_id}")
end
```

A subscriber made this way is an ordinary `ActiveSupport::Notifications` subscriber: an error it raises reaches the emitting code. Use `subscribe_all` and check the name when that matters.

### Common uses

- **Metrics** — count events, measure payload values
- **Alerting** — trigger alerts on specific events or unusual patterns
- **Audit logging** — write each event with its actor to an audit trail
- **Forwarding** — send every event, with its metadata, to another system
- **Debugging** — temporarily subscribe to see what's flowing through the bus
