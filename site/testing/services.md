# Testing Services

Services are designed to be tested as standalone units — explicit inputs, explicit outputs, no HTTP context, no job infrastructure. Call `.call` with arguments, assert on the `Response`.

## Setup

```ruby
# spec/spec_helper.rb
require 'servus/testing'

RSpec.configure do |config|
  config.include Servus::Testing::ResponseBuilders
end
```

This gives you the response builders and the RSpec matchers. For Minitest, see [Testing with Minitest](/testing/minitest).

## Testing a service

### Complete path

```ruby
RSpec.describe Treasury::TransferGold::Service do
  let(:from_account) { create(:account, balance: 1000) }
  let(:to_account) { create(:account, balance: 500) }
  let(:gold_dragons) { 50 }

  subject(:result) do
    described_class.call(
      from_account: from_account,
      to_account: to_account,
      gold_dragons: gold_dragons
    )
  end

  it "transfers gold between accounts" do
    expect { result }
      .to change { from_account.reload.balance }.from(1000).to(950)
      .and change { to_account.reload.balance }.from(500).to(550)
  end

  it "returns the transfer details" do
    expect(result).to be_completed
    expect(result.data.transferred).to eq(50)
    expect(result.data.from_balance).to eq(950)
    expect(result.data.to_balance).to eq(550)
  end
end
```

No controller setup, no request context, no job queue. The service is a function: arguments in, response out. One test proves the side effects (account balances changed), the other proves the response shape.

Notice the tests only assert on expected values — they don't check types, presence of required fields, or basic validation constraints. The schema enforces all of that before `call` runs. Your tests focus on business outcomes, not defensive checks that the schema already guarantees.

### Decline path

Decline tests should prove two things: the side effects didn't happen, and the response carries the right reason. Since the `subject` and `let` blocks are already defined, each decline scenario just overrides the inputs that trigger it:

```ruby
describe "when accounts are the same" do
  let(:to_account) { from_account }

  it "does not change any balances" do
    expect { result }.not_to change { from_account.reload.balance }
  end

  it "declines with the same-account code" do
    expect(result).to be_declined
    expect(result.reason.code).to eq(:"treasury.same_account")
    expect(result.reason.message).to eq("Cannot transfer to the same account")
  end
end
```

### Guard declines

```ruby
describe "when the sender cannot cover the transfer" do
  let(:from_account) { create(:account, balance: 10) }

  it "does not change any balances" do
    expect { result }.not_to change { [from_account.reload.balance, to_account.reload.balance] }
  end

  it "declines with the guard's code" do
    expect(result).to be_declined
    expect(result.reason.code).to eq(:"treasury.insufficient_funds")
  end
end
```

A [guard's](/features/guards) decline produces the same `Response` as any other decline, so you test it the same way. Test the guard's rule itself in [its own spec](/testing/guards).

## What NOT to test

### Don't test schema validation

The schema is the test. If you defined `gold_dragons: { type: "integer", minimum: 1 }`, you don't need a spec that passes a string and asserts `Servus::InvalidArgumentsError`. The schema already guarantees that — testing it is testing Servus, not your code.

### Don't test the framework lifecycle

Don't assert that logging happened, that the duration was measured, or that arguments were validated. Those are Servus's responsibility. Test your business logic.

## Testing composition

When a service calls other services, the best test is no mock at all — let the full call chain execute. The truest proof that a system works is running the code it will actually run.

When that's not practical (external dependencies, slow operations, complex setup), mock the downstream service's result and assert it was called with the expected arguments. This is the same principle as endpoint testing: you don't make a real network request in your test runner, but you trust the API has a stable request/response shape guaranteed by its schema.

```ruby
RSpec.describe Treasury::SettleLedger::Service do
  let(:ledger) { create(:ledger, entries: 3) }

  subject(:result) { described_class.call(ledger_id: ledger.id) }

  describe "when all transfers complete" do
    let(:transfer_completed) { servus_completed_response(transferred: 50) }

    before do
      allow(Treasury::TransferGold::Service)
        .to receive(:call)
        .with(
          from_account: a_kind_of(Integer),
          to_account: a_kind_of(Integer),
          gold_dragons: a_kind_of(Integer)
        )
        .and_return(transfer_completed)
    end

    it "calls TransferGold for each entry" do
      result

      expect(Treasury::TransferGold::Service).to have_received(:call).exactly(3).times
    end

    it "completes" do
      expect(result).to be_completed
    end
  end

  describe "when a transfer declines" do
    let(:transfer_declined) { servus_declined_response(:"treasury.insufficient_funds", data: { available: 10 }) }

    before do
      allow(Treasury::TransferGold::Service)
        .to receive(:call)
        .and_return(transfer_declined)
    end

    it "propagates the downstream decline" do
      expect(result).to be_declined
      expect(result.reason.code).to eq(:"treasury.insufficient_funds")
    end
  end
end
```

### The `call_service` matcher

`call_service` asserts that a block calls a service:

```ruby
expect { described_class.call(ledger_id: ledger.id) }
  .to call_service(Audit::Record::Service).with(hash_including(ledger_id: ledger.id))
```

Without `.async`, the service runs as usual and the caller gets its real response; the matcher only records the call. To keep a service from running, stub `.call` with a response as above.

With `.async`, it stubs `call_async` and `set(...).call_async`, so no job is enqueued. See [Testing Events](/testing/events#testing-event-classes).

## Response builders

`Servus::Testing::ResponseBuilders` builds `Response` objects for stubbing a service, without calling the constructor directly.

### `servus_completed_response`

```ruby
servus_completed_response(transferred: 50, from_balance: 950, to_balance: 550)
# => a completed Response; its data reads as data.transferred, data.from_balance, data.to_balance
```

### `servus_declined_response`

```ruby
servus_declined_response(:"treasury.insufficient_funds", data: { available: 10 })
# => a declined Response whose reason has the catalog entry's kind and message
```

It takes the same arguments as [`decline`](/features/error-handling): the full code of a catalog entry, and `message:` and `data:`. It raises `Servus::Codes::UnknownCodeError` for a code that is not in the catalog. Nothing else is checked: not the data against the entry's `data` schema, and not the reason against the stubbed service's [decline schema](/features/schema-validation#decline-schemas). Give it the keys the entry's message interpolates, and a code the service can decline with.

## Stream helpers

A service that [streams](/features/streaming) returns an `Enumerable`, so a spec reads it with `to_a`:

```ruby
stream = Reports::LedgerExport::Service.call(range: range).data

expect(stream.to_a).to all(include(:id, :amount))
expect(stream.reason).to be_nil
```

For actions that send a stream with `stream_sse`, include `Servus::Testing::StreamHelpers`:

```ruby
RSpec.configure do |config|
  config.include Servus::Testing::StreamHelpers
end
```

`sse_events` parses the events of the response. Each has an `event` name and its `data`: parsed from JSON when it is JSON, else the text as sent, its `data:` lines joined by newlines:

```ruby
get reply_path, params: { prompt: "Winter is" }

expect(sse_events(response).map(&:event)).to eq(%w[token token token])
expect(sse_events(response).last.data).to eq("text" => "coming")
```

A body sent with `stream_body` is read whole in a request spec, so `response.body` holds it.

## Response matchers

These matchers simplify assertions on service responses, replacing multi-line checks with single-line expectations.

### `be_completed`

```ruby
expect(result).to be_completed
```

### `be_declined`

Match any decline, or narrow it by a full code, a group or `kind:`, and by message and data:

```ruby
expect(result).to be_declined
expect(result).to be_declined(:"treasury.insufficient_funds")
expect(result).to be_declined(:treasury)               # any code in the group
expect(result).to be_declined(kind: :unprocessable)         # any decline of the kind
expect(result).to be_declined(kind: :not_found).with_message("Account not found")
expect(result).to be_declined(:"treasury.insufficient_funds").with_data(available: 10)
```

The name is matched with [`reason.matches?`](/features/error-handling#the-reason). A name that is neither a code nor a group in the catalog raises `Servus::Codes::UnknownCodeError`, so a typo fails the spec instead of passing it. `with_data` accepts RSpec matchers, such as `with_data(hash_including(available: 10))`.

These replace verbose multi-line assertions:

```ruby
# Before
expect(result).to be_declined
expect(result.reason.code).to eq(:"treasury.insufficient_funds")
expect(result.reason.data.available).to eq(10)

# After
expect(result).to be_declined(:"treasury.insufficient_funds").with_data(available: 10)
```

### `raise_service_error`

A decline an action has no handler for is raised as `Servus::Error`. `raise_service_error` matches any, or narrows it by a full code, a group or `kind:`:

```ruby
expect { post transfers_path, params: }.to raise_service_error
expect { post transfers_path, params: }.to raise_service_error(:"treasury.insufficient_funds")
expect { post transfers_path, params: }.to raise_service_error(:treasury)
expect { post transfers_path, params: }.to raise_service_error(kind: :unprocessable)
```

It combines with `.and change { ... }`, but not with `raise_error` or a second `raise_service_error`.

Rails' default test environment answers an exception that has a status with an error page instead of raising it, so a request spec sees the exception only with `show_exceptions` set to `:none`. See [Controllers](/rails/controllers#testing).

### `have_schema`

Assert that a service or event class has a schema defined. See [Enforcing schema usage](/features/schema-validation#enforcing-schema-usage) for details.

```ruby
expect(described_class).to have_schema(:arguments)
expect(described_class).to have_schema(:result)
expect(described_class).to have_schema(:payload)
```

## Event matchers

These matchers test that a **service emits the expected events** — they don't test Event class behavior. For testing Event classes, see [Testing Events](/testing/events).

### `emit_event`

Assert that a service emits an event:

```ruby
it "emits gold_transferred when it completes" do
  expect {
    described_class.call(
      from_account: from_account,
      to_account: to_account,
      gold_dragons: 50
    )
  }.to emit_event(:gold_transferred_event)
end
```

Assert the event payload:

```ruby
it "emits gold_transferred with the transfer amount" do
  expect {
    described_class.call(
      from_account: from_account,
      to_account: to_account,
      gold_dragons: 50
    )
  }.to emit_event(:gold_transferred_event).with(hash_including(transferred: 50))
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

### Asserting non-emission

Use `not_to emit_event` to assert that a service does **not** emit an event. This is particularly useful when testing conditional emissions — verifying the event is suppressed when the condition is not met:

```ruby
it "does not emit large_transfer_event for small transfers" do
  expect {
    described_class.call(
      from_account: from_account,
      to_account: to_account,
      gold_dragons: 10  # below the 100-dragon threshold
    )
  }.not_to emit_event(:large_transfer_event)
end
```

Combine with `emit_event` in the same example group to fully specify conditional behavior:

```ruby
context "when transfer exceeds 100 gold dragons" do
  it { expect { described_class.call(gold_dragons: 150, **accounts) }.to emit_event(:large_transfer_event) }
  it { expect { described_class.call(gold_dragons: 150, **accounts) }.not_to emit_event(:standard_transfer_event) }
end

context "when transfer is 100 gold dragons or fewer" do
  it { expect { described_class.call(gold_dragons: 50, **accounts) }.not_to emit_event(:large_transfer_event) }
  it { expect { described_class.call(gold_dragons: 50, **accounts) }.to emit_event(:standard_transfer_event) }
end
```

