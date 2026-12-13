# Testing Events

Event testing covers two things separately: that a service emits the right events, and that an Event class invokes the right services when an event fires. Testing them independently means you can refactor either side with clear feedback about what changed.

## Testing that a service emits events

Use the `emit_event` matcher to assert a service emits an event when it completes or declines:

```ruby
RSpec.describe Treasury::TransferGold::Service do
  let(:from_account) { create(:account, balance: 1000) }
  let(:to_account) { create(:account, balance: 500) }

  it "emits gold_transferred when it completes" do
    expect {
      described_class.call(
        from_account: from_account,
        to_account: to_account,
        gold_dragons: 50
      )
    }.to emit_event(:gold_transferred_event)
  end

  it "emits with the transfer amount in the payload" do
    expect {
      described_class.call(
        from_account: from_account,
        to_account: to_account,
        gold_dragons: 50
      )
    }.to emit_event(:gold_transferred_event).with(hash_including(transferred: 50))
  end
end
```

You can also pass an Event class instead of a symbol:

```ruby
expect {
  described_class.call(
    from_account: from_account,
    to_account: to_account,
    gold_dragons: 50
  )
}.to emit_event(GoldTransferredEvent)
```

### Matching the metadata

`with_metadata` matches the event's [metadata](/features/event-bus#metadata), as a hash (`Metadata#to_h`): `actor`, `attributes`, `service`, `correlation_id` and the rest:

```ruby
it "records who made the transfer" do
  expect {
    Servus.with_context(actor: "gid://treasury/User/7") do
      described_class.call(from_account: from_account, to_account: to_account, gold_dragons: 50)
    end
  }.to emit_event(:gold_transferred_event)
    .with(hash_including(transferred: 50))
    .with_metadata(hash_including(actor: "gid://treasury/User/7", service: "Treasury::TransferGold::Service"))
end
```

With both, the matcher passes when one emitted event of that name matches `with` and `with_metadata` together. `service` is the service's name, a String.

### Counting

`emit_event` passes when at least one matching event is emitted. `once` and `exactly(n).times` pass only when exactly that many are, so a service that emits an event twice fails:

```ruby
it "emits gold_transferred once" do
  expect {
    described_class.call(from_account: from_account, to_account: to_account, gold_dragons: 50)
  }.to emit_event(:gold_transferred_event).once
end

it "emits one per transfer" do
  expect {
    2.times { described_class.call(from_account: from_account, to_account: to_account, gold_dragons: 50) }
  }.to emit_event(:gold_transferred_event).exactly(2).times
end
```

Only the events that match `with` and `with_metadata` are counted.

## Testing Event classes

Event classes are tested by calling their `handle` class method with a payload. `handle` runs the class's own `enqueue` declarations directly: it does not validate the payload or ask the other routers. Services declared with `enqueue` are always enqueued, so assert with the `.async` chain — `call_service` without it looks for a synchronous `.call`, which an Event class never makes:

```ruby
RSpec.describe GoldTransferredEvent do
  let(:payload) do
    {
      transferred: 50,
      from_balance: 950,
      to_balance: 550
    }
  end

  it "enqueues Ledger::RecordEntry" do
    expect {
      described_class.handle(payload)
    }.to call_service(Ledger::RecordEntry::Service).async
  end

  it "enqueues it with the expected arguments" do
    expect {
      described_class.handle(payload)
    }.to call_service(Ledger::RecordEntry::Service).async.with(
      amount: payload[:transferred]
    )
  end
end
```

### Matching the arguments

`.with` names the service's arguments: the hash the `enqueue` block maps the payload to, or the whole payload when there is no block. It matches that hash as a whole, so use `hash_including` to name only some of the keys:

```ruby
expect {
  described_class.handle(payload)
}.to call_service(Ravens::DispatchMessage::Service).async
  .with(hash_including(message: /150 gold dragons/))
```

The scheduling options of the `enqueue` declaration (`queue:`, `wait:`, `priority:` and the rest) are not part of `.with`. To assert on them, use rspec-rails' `have_enqueued_job` with the job class Servus defines beside the service, `Ravens::DispatchMessage::ServiceJob` for `Ravens::DispatchMessage::Service`:

```ruby
expect {
  described_class.handle(payload)
}.to have_enqueued_job(Ravens::DispatchMessage::ServiceJob).on_queue("ravens")
```

## Testing conditional invocations

When an Event class uses `if:` or `unless:` conditions, test both paths:

```ruby
RSpec.describe GoldTransferredEvent do
  context "when transfer exceeds 100 gold dragons" do
    let(:payload) { { transferred: 150, from_balance: 850, to_balance: 650 } }

    it "dispatches a raven" do
      expect {
        described_class.handle(payload)
      }.to call_service(Ravens::DispatchMessage::Service).async
    end
  end

  context "when transfer is 100 or less" do
    let(:payload) { { transferred: 50, from_balance: 950, to_balance: 550 } }

    it "does not dispatch a raven" do
      expect {
        described_class.handle(payload)
      }.not_to call_service(Ravens::DispatchMessage::Service).async
    end
  end
end
```

Negated, `call_service` passes when the service is not called, or not with the arguments `.with` names.
