# Events

Services can emit events that trigger follow-up work without absorbing every downstream concern into the `call` method. One successful transfer can notify a ledger, send a receipt, and update analytics — without the transfer service knowing any of that exists.

## Emitting events

Declare events with the `emits` DSL. The framework fires them automatically after [result validation](/core/call-chain#_5-validate-the-result):

```ruby
class Treasury::TransferGold::Service < Servus::Base
  emits :gold_transferred_event, on: :success
  emits :transfer_failed_event, on: :failure
  emits :transfer_error_event, on: :error!

  def call
    from_account.withdraw!(@gold_dragons)
    to_account.deposit!(@gold_dragons)

    success(
      transferred: @gold_dragons,
      from_balance: from_account.balance,
      to_balance: to_account.balance
    )
  end
end
```

### Default payloads

| Trigger | Payload |
| --- | --- |
| `:success` | `result.data` — the hash you passed to `success(...)` |
| `:failure` | `result.error.to_h` — `{ code:, kind:, message:, data: }` |
| `:error!` | `result.error.to_h` — emitted before the exception is raised |

A payload is [plain data](#payloads-are-plain-data), so a success payload holds ids and values, not records.

### Custom payloads

Override the default payload with a block:

```ruby
emits :gold_transferred_event, on: :success do |result|
  {
    from: result.data.from_balance,
    to: result.data.to_balance,
    amount: result.data.transferred
  }
end
```

Or a method reference:

```ruby
emits :gold_transferred_event, on: :success, with: :transfer_payload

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
  emits :gold_transferred_event, on: :success

  emits :ledger_entry_recorded_event, on: :success do |result|
    { amount: result.data.transferred, balance: result.data.from_balance }
  end

  emits :vault_audited_event, on: :success, with: :audit_payload

  private

  def audit_payload(result)
    { vault: @from_account.vault_id, moved: result.data.transferred }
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

Both options accept a **lambda/proc** or a **method reference** (Symbol). The condition always receives the `result` object, giving it access to `result.data`, `result.error`, `result.success?`, and `result.failure?`.

::: info Conditions vs payload builders
The `&block` position on `emits` is already taken by the payload builder. Conditions must be passed as `if:` or `unless:` options — a proc/lambda or a Symbol naming a private instance method.
:::

#### `if:` with a lambda

The event fires only when the lambda returns a truthy value:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  # Only notify the Iron Bank for large transfers
  emits :large_transfer_event, on: :success, if: ->(result) { result.data.transferred > 100 }

  def call
    from_account.withdraw!(@gold_dragons)
    to_account.deposit!(@gold_dragons)
    success(transferred: @gold_dragons, from_balance: from_account.balance, to_balance: to_account.balance)
  end
end
```

#### `unless:` with a lambda

The event fires only when the lambda returns a falsy value:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  # Skip the standard receipt for large transfers (they get a different event)
  emits :standard_transfer_event, on: :success, unless: ->(result) { result.data.transferred > 100 }

  def call
    # ...
  end
end
```

#### `if:` with a method reference

Pass a Symbol to call a private instance method. The method receives the same `result` object:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  emits :vip_transfer_event, on: :success, if: :vip_sender?

  def call
    from_account.withdraw!(@gold_dragons)
    to_account.deposit!(@gold_dragons)
    success(transferred: @gold_dragons, account_tier: from_account.tier)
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
  emits :transfer_failed_event, on: :failure, unless: :suspended_account?

  def call
    # ...
  end

  private

  def suspended_account?(result)
    result.error.matches?(:"treasury.account_suspended")
  end
end
```

#### Combining `if:` and `unless:`

Both conditions must pass for the event to emit. If either blocks, the event is skipped:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  emits :audit_transfer_event, on: :success,
    if: ->(result) { result.data.transferred > 50 },
    unless: :internal_transfer?

  def call
    # ...
  end

  private

  def internal_transfer?(result)
    @to_account.internal?
  end
end
```

::: tip Emission vs invocation conditions
`if:`/`unless:` on `emits` gate the **event itself** — when the condition fails, the event never enters the bus and no handlers run.

The `if:`/`unless:` on `enqueue` (inside an Event class) gate a **specific handler** — the event fires and reaches the bus, but only matching handlers are invoked. Use emission conditions when the entire event is irrelevant; use invocation conditions when only some handlers should react.
:::

## Handling events

A service can emit events without knowing or caring whether anything is listening. The service's job ends when the event fires — it has no dependency on what happens next.

When you want to react to an event, you create an Event class. An Event class subscribes to a single event name and declares which services to invoke when that event fires. It inherits from `Servus::Event`, uses `event_name` to set (or override) the name, and uses `enqueue` to wire up each response. The Event class's job is purely coordination — it maps the event payload to service arguments and routes the resulting jobs. No business logic belongs here.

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
    { transfer_id: payload[:transfer_id] }
  end

  enqueue Ravens::SendReceipt::Service do |payload|
    { amount: payload[:transferred], from: payload[:from_balance] }
  end
end
```

Each `enqueue` block maps the event payload to the service's keyword arguments. A single Event class can enqueue multiple services — they all react to the same event. If no block is given, the full payload is passed through as params.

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

Running a reaction inline would put its latency and its failures back into the emitting service — an exception in a follow-up would propagate through a service that already succeeded, and its caller would never receive the result. That is the coupling events exist to remove, which is why the choice is gone rather than merely discouraged.

::: warning Events require ActiveJob
Because invocation always enqueues, an Event class that declares `enqueue` needs ActiveJob loaded. In Rails that is automatic. Elsewhere, emitting an event with a declaration raises `Servus::Events::Errors::AsyncBackendMissingError`. Servus's core — services, schemas, guards, and the bus itself — works without it. A job adapter for non-Rails hosts is planned.
:::

### Conditional invocation

Invocations can be gated with `if:` or `unless:` lambdas that receive the event payload. The service is only invoked when the condition passes:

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
Enforcement resolves the event name through the registry, and an Event class
registers itself when it loads. Rails' railtie loads `app/events/**/*_event.rb`
at boot, so following that naming convention is enough. An Event class in a
file that doesn't match — or a non-Rails host that never requires it — will look
unregistered and trip the raise even though it has a perfectly good schema.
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
| `subject` | The payload value the Event class's `subject` names |
| `service` | The name of the service that emitted it, or `nil` for `SomeEvent.emit` |

Subscribers get the metadata as a third argument (see [Subscribing](#subscribing)). It is taken when the event is emitted, in the emitter's context. The payload schema never sees it, and `enqueue` blocks are given the payload alone.

To say who is acting, set it once with [`Servus.with_context`](/features/context) rather than in each payload:

```ruby
Servus.with_context(actor: "gid://treasury/User/7", tenant: "acme") do
  Treasury::TransferGold::Service.call(**transfer_params)
end
# Every event the transfer emits has metadata.actor "gid://treasury/User/7"
# and metadata.attributes { tenant: "acme" }.
```

### The subject

`subject` names the payload key that says what the event is about. Its value is the event's `metadata.subject`, so a subscriber can file every event under the record it concerns without knowing each payload's shape:

```ruby
class GoldTransferredEvent < Servus::Event
  subject :from_account_id
end

# emitted with { transferred: 50, from_account_id: 1, to_account_id: 2 }
metadata.subject # => 1
```

An event that declares no subject, or a payload without the key, has a `nil` subject.

## Payloads are plain data

A payload is handed to jobs and to subscribers, so it holds only plain data: strings, numbers, booleans, `nil`, symbols, and arrays and hashes of them. An id, not a record. Anything else raises `Servus::Events::Errors::InvalidPayloadError` when the event is emitted, naming where it sits:

```ruby
GoldTransferredEvent.emit({ transfer: transfer })
# => Servus::Events::Errors::InvalidPayloadError: Event :gold_transferred_event payload must be plain
#    JSON data; /transfer is Transfer: #<Transfer id: 12 ...>. Emit an id or a string in its place.
```

A `Time` is not plain data either: emit `time.iso8601`, or read `metadata.occurred_at`.

## Events wait for the commit

An event emitted inside an ActiveRecord transaction goes out once the outermost transaction commits. One that rolls back never goes out, so no handler runs for a change that was never saved:

```ruby
ActiveRecord::Base.transaction do
  transfer = Transfer.create!(amount: 50)
  GoldTransferredEvent.emit({ transfer_id: transfer.id })  # validated now, dispatched at the commit
  raise ActiveRecord::Rollback                              # so it is never dispatched
end
```

The payload is validated and the metadata taken when the event is emitted. Only the dispatch waits: the subscribers, the `emit.servus` notification and the jobs `enqueue` declares. A service called inside a transaction therefore dispatches its events after the call has returned, once the caller's transaction commits.

A [`failure`](/features/error-handling) that leaves a transaction commits it, so an event emitted before the failure in that block still goes out.

Rails' transactional tests run each test in a transaction that does not count here, so a spec sees events dispatched at once. Outside ActiveRecord, events are dispatched at once.

## Emitting events without a service

Event classes provide an `emit` class method for triggering events from controllers, jobs, or other code that isn't a Servus service:

```ruby
class TransfersController < ApplicationController
  after_action :emit_transfer_event, only: :create

  def create
    @transfer = Transfer.create!(transfer_params)
    render json: @transfer, status: :created
  end

  private

  def emit_transfer_event
    GoldTransferredEvent.emit({
      transferred: @transfer.amount,
      from_balance: @transfer.from_account.balance,
      to_balance: @transfer.to_account.balance
    })
  end
end
```

When a payload schema is defined on the Event class, `emit` validates the payload before dispatching.

A service's `emits` and an Event class's `emit` are the two ways to emit an event. Both validate the payload first. The bus has no public `emit`.

## Event name inference

The event name is inferred from the class name by default — `GoldTransferredEvent` becomes `:gold_transferred_event`. You can override this with an explicit `event_name` call:

```ruby
class GoldTransferredEvent < Servus::Event
  event_name :custom_gold_event  # overrides inference
end
```

Each event name maps to exactly one Event class. Attempting to register a second class for the same name raises an error.

## Routing

When an event is emitted, the bus delegates to configured routers to resolve which services to invoke. Each router returns a list of `Invocation` objects; the Bus deduplicates by key (first wins) and executes.

Servus ships with `ClassRouter` as the default — it reads `enqueue` declarations from Event classes. Applications can add additional routers (e.g. a data-driven router backed by a database) via configuration:

```ruby
Servus.configure do |config|
  config.routers = [
    Servus::Events::ClassRouter.new,
    MyApp::DataDrivenRouter.new
  ]
end
```

A router subclasses `Servus::Events::Router` and implements `resolve(event_name, payload)`, returning one `Invocation` per service to enqueue. An invocation's `options` take the same scheduling options as `enqueue`: `queue:`, `wait:`, `wait_until:`, and `priority:`. Evaluate any conditions inside `resolve` — the Bus does no further filtering:

```ruby
class MyApp::DataDrivenRouter < Servus::Events::Router
  def resolve(event_name, payload)
    Subscription.where(event: event_name.to_s).map do |subscription|
      Servus::Events::Invocation.new(
        service: subscription.service_class,
        params: { amount: payload[:transferred] },
        options: { queue: subscription.queue }
      )
    end
  end
end
```

Routers are processed in array order. Invocations within each router preserve declaration order. This ordering is a guarantee, not an implementation detail. The deduplication key is the service and its params, not the options, so when two routers return the same service with the same params, the first router's invocation — and its scheduling — wins.

## Conventions

### Location and namespacing

Event classes live in `app/events/` and should always stay top-level — no namespacing. Events are global by design. They exist as an orchestration layer across decoupled domains, not within any single one.

This is intentional. A service inside one Rails engine can emit an event, and an Event class at the project root can subscribe to it and invoke services in a completely different engine. Namespacing Event classes inside a domain would defeat that purpose.

```
app/events/
├── gold_transferred_event.rb
├── message_dispatched_event.rb
└── account_closed_event.rb
```

### Naming

- **Files**: `_event.rb` suffix — `gold_transferred_event.rb`, `message_dispatched_event.rb`
- **Classes**: PascalCase with `Event` suffix — `GoldTransferredEvent`, `MessageDispatchedEvent`
- **Event names**: inferred from class name — `:gold_transferred_event`, `:message_dispatched_event`

## Subscribing

Every event is published through `ActiveSupport::Notifications` as `servus.events.<event name>`, inside an `emit.servus` notification (see [Instrumentation](/features/instrumentation#emit-servus)). Both carry `{ payload:, metadata: }`.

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
  StatsD.measure("transfers.amount", event.payload[:payload][:transferred])
end
```

A subscriber made this way is an ordinary `ActiveSupport::Notifications` subscriber: an error it raises reaches the emitting code. Use `subscribe_all` and check the name when that matters.

### Common uses

- **Metrics** — count events, measure payload values
- **Alerting** — trigger alerts on specific events or unusual patterns
- **Audit logging** — write each event with its actor and subject to an audit trail
- **Forwarding** — send every event, with its metadata, to another system
- **Debugging** — temporarily subscribe to see what's flowing through the bus
