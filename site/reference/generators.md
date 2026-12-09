# Generators Reference

Full reference for all Servus Rails generators — commands, arguments, options, and generated output.

## `servus:service`

Generates a service class and its spec.

```bash
rails g servus:service treasury/transfer_gold from_account to_account gold_dragons:integer

=> create  app/services/treasury/transfer_gold/service.rb
=> create  spec/services/treasury/transfer_gold/service_spec.rb
```

| Argument | Required | Description |
| --- | --- | --- |
| `name` | Yes | Namespaced service name (e.g., `treasury/transfer_gold`) |
| `parameters` | No | Space-separated keyword arguments, each `name` or `name:type` (e.g., `from_account gold_dragons:integer`). The type is a JSON Schema type and goes into the arguments schema. |

| Option | Description |
| --- | --- |
| `--no-docs` | Skip YARD documentation comments and TODO scaffolding. The `schema` declaration is still generated — it is code, not documentation. |

### Generated service

With parameters:

```ruby
# app/services/treasury/transfer_gold/service.rb
module Treasury
  module TransferGold
    class Service < Servus::Base
      schema(
        arguments: {
          type: 'object',
          required: %w[from_account to_account gold_dragons],
          properties: {
            from_account: {},
            to_account: {},
            gold_dragons: { type: 'integer' }
          }
        },
        result: {
          type: 'object',
          required: [],
          properties: {}
        }
      )

      def initialize(from_account:, to_account:, gold_dragons:)
        @from_account = from_account
        @to_account = to_account
        @gold_dragons = gold_dragons
      end

      def call
        # TODO: Implement service logic here
        success({})
      end

      private

      attr_reader :from_account, :to_account, :gold_dragons
    end
  end
end
```

Without parameters:

```ruby
# app/services/treasury/transfer_gold/service.rb
module Treasury
  module TransferGold
    class Service < Servus::Base
      schema(
        arguments: {
          type: 'object',
          required: [],
          properties: {}
        },
        result: {
          type: 'object',
          required: [],
          properties: {}
        }
      )

      def call
        # TODO: Implement service logic here
        success({})
      end
    end
  end
end
```

### Generated spec

```ruby
# spec/services/treasury/transfer_gold/service_spec.rb
RSpec.describe Treasury::TransferGold::Service do
  let(:from_account) { nil } # TODO: Set valid test value
  let(:to_account) { nil } # TODO: Set valid test value
  let(:gold_dragons) { nil } # TODO: Set valid test value

  describe '#call' do
    # TODO: Add your tests here
  end
end
```

### Destroy

```bash
rails d servus:service treasury/transfer_gold
```

---

## `servus:event`

Generates an Event class and spec.

```bash
rails g servus:event gold_transferred

=> create  app/events/gold_transferred_event.rb
=> create  spec/events/gold_transferred_event_spec.rb
```

| Argument | Required | Description |
| --- | --- | --- |
| `name` | Yes | Event name in snake_case, optionally namespaced (e.g., `gold_transferred`, `treasury/gold_transferred`) |

| Option | Description |
| --- | --- |
| `--no-docs` | Skip YARD documentation comments and TODO scaffolding. The `schema` declaration is still generated — it is code, not documentation. |

### Generated Event class

```ruby
# app/events/gold_transferred_event.rb
class GoldTransferredEvent < Servus::Event
  schema payload: {
    type: 'object',
    description: 'GoldTransferredEvent event payload'
  }

  # enqueue YourService do |payload|
  #   { example_arg: payload[:example_field] }
  # end
end
```

### Generated spec

```ruby
# spec/events/gold_transferred_event_spec.rb
RSpec.describe GoldTransferredEvent do
  let(:payload) do
    {
      # TODO: Add sample payload fields
    }
  end

  # TODO: Add tests for service invocations
end
```

### Destroy

```bash
rails d servus:event gold_transferred
```

---

## `servus:guard`

Generates a guard class and spec.

```bash
rails g servus:guard eligible_transfer

=> create  app/guards/eligible_transfer_guard.rb
=> create  spec/guards/eligible_transfer_guard_spec.rb
```

| Argument | Required | Description |
| --- | --- | --- |
| `name` | Yes | Guard name in snake_case, optionally namespaced (e.g., `eligible_transfer`, `treasury/eligible_transfer`) |

| Option | Description |
| --- | --- |
| `--no-docs` | Skip YARD documentation comments and TODO scaffolding. The `schema` declaration is still generated — it is code, not documentation. |

### Generated guard

```ruby
# app/guards/eligible_transfer_guard.rb
class EligibleTransferGuard < Servus::Guard
  # The full code of the catalog entry this guard fails with. Declare it in
  # your error catalog (config/servus/errors.yml), then uncomment. The block
  # returns the error's data, which the entry's message interpolates. Until
  # then, the guard fails with servus.guards.failed.
  #
  # error :"guards.eligible_transfer" do
  #   { balance: account.balance, required: amount }
  # end

  def test?
    # TODO: Implement the condition
    true
  end
end
```

### Generated spec

```ruby
# spec/guards/eligible_transfer_guard_spec.rb
RSpec.describe EligibleTransferGuard do
  describe '#test?' do
    it 'returns true when validation passes' do
      guard = described_class.new
      expect(guard.test?).to be true
    end
  end

  describe '#error' do
    it 'fails as a guard, with the kind of its code' do
      error = described_class.new.error

      expect(error).to be_guard
      expect(error.kind).to eq(:unprocessable)
    end
  end

  describe 'method registration' do
    it 'defines enforce_eligible_transfer! on Servus::Guards' do
      expect(Servus::Guards.method_defined?(:enforce_eligible_transfer!)).to be true
    end

    it 'defines check_eligible_transfer? on Servus::Guards' do
      expect(Servus::Guards.method_defined?(:check_eligible_transfer?)).to be true
    end
  end
end
```

### Destroy

```bash
rails d servus:guard eligible_transfer
```

---

## Configuration

All generators respect the directory settings in `Servus.configure`. Specs mirror the source directory under `tests_dir`, without the leading `app/`: a guard in `app/guards` gets its spec in `spec/guards`.

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.services_dir = "app/services"  # default: "app/services"
  config.events_dir   = "app/events"    # default: "app/events"
  config.guards_dir   = "app/guards"    # default: "app/guards"
  config.tests_dir    = "spec"          # default: "spec"
end
```

See [Configuration](/rails/configuration) for all options.
