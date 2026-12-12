# Generators Reference

Full reference for all Servus Rails generators — commands, arguments, options, and generated output.

## `servus:install`

Sets Servus up in a Rails application.

```bash
rails g servus:install

=> create  config/servus/codes/codes.yml
=> create  config/initializers/servus.rb
```

It takes no arguments. `codes.yml` holds `codes: {}` and a commented example of a kind and an entry, ready for your first [catalog entries](/features/code-catalog). The initializer holds the settings most applications change, commented out:

```ruby
# config/initializers/servus.rb
# frozen_string_literal: true

# Servus works without configuration. Uncomment what you want to change.
# Docs: https://zarpay.github.io/servus/rails/configuration

Servus.configure do |config|
  # Where the code catalog is read from: a file, or a glob of files.
  # config.codes_path = 'config/servus/codes/**/*.yml'

  # Keeps sensitive arguments out of the service-call log lines.
  # config.log_filter_parameters = Rails.application.config.filter_parameters
end
```

---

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
| `parameters` | No | Space-separated arguments, each `name` or `name:type` (e.g., `from_account gold_dragons:integer`). Each becomes a required property of the arguments schema; the type is a JSON Schema type. |

| Option | Description |
| --- | --- |
| `--no-docs` | Leave out the YARD documentation comments and commented examples. The `schema` declaration and the TODO placeholders are still generated. |

### Generated service

The files below are the output with `--no-docs`. Without it, the service also carries YARD comments with example calls (`call` and `call_async`), and examples of `complete` and `decline` above `call`.

With parameters:

```ruby
# app/services/treasury/transfer_gold/service.rb
# frozen_string_literal: true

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

      def call
        # TODO: Implement service logic here
        complete({})
      end
    end
  end
end
```

The service has no `initialize`. Servus builds it from the arguments schema and gives it a private reader for each argument, so `call` reads `from_account`, `to_account` and `gold_dragons` (see [Arguments](/core/service-objects#arguments)).

Without parameters, the schema lists no properties, and the service takes no arguments:

```ruby
# app/services/treasury/transfer_gold/service.rb
# frozen_string_literal: true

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
        complete({})
      end
    end
  end
end
```

### Generated spec

Without `--no-docs`, the spec also opens with commented example tests for a completed call, a declined one, an emitted event and an enqueued job.

```ruby
# spec/services/treasury/transfer_gold/service_spec.rb
# frozen_string_literal: true

require 'rails_helper'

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
| `name` | Yes | Event name in snake_case, optionally namespaced (e.g., `gold_transferred`, `treasury/gold_transferred`). A trailing `_event` is optional: `gold_transferred_event` generates the same class. |

| Option | Description |
| --- | --- |
| `--no-docs` | Leave out the YARD documentation comments and commented examples. The `schema` declaration and the TODO placeholder are still generated. |

A namespaced name nests the class in a module for each part and keeps the namespace in the paths: `treasury/gold_transferred` generates `Treasury::GoldTransferredEvent` in `app/events/treasury/gold_transferred_event.rb`.

### Generated Event class

With `--no-docs`:

```ruby
# app/events/gold_transferred_event.rb
# frozen_string_literal: true

class GoldTransferredEvent < Servus::Event
  schema payload: {
    type: 'object',
    description: 'GoldTransferredEvent event payload'
  }
end
```

Without `--no-docs`, the class also carries YARD comments with examples of `emit` and of `enqueue` and its options, and a commented `enqueue` to fill in:

```ruby
  # enqueue YourService do |payload|
  #   { example_arg: payload[:example_field] }
  # end
```

### Generated spec

With `--no-docs`:

```ruby
# spec/events/gold_transferred_event_spec.rb
# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GoldTransferredEvent do
  let(:payload) do
    {
      # TODO: Add sample payload fields
    }
  end
end
```

Without `--no-docs`, it also has a commented example test using `call_service(...).async`.

### Destroy

```bash
rails d servus:event gold_transferred
```

---

## `servus:guard`

Generates a guard class and spec. Arguments are written into the guard's `schema arguments:`, as `servus:service` does.

```bash
rails g servus:guard sufficient_balance account amount:integer

=> create  app/guards/sufficient_balance_guard.rb
=> create  spec/guards/sufficient_balance_guard_spec.rb
```

| Argument | Required | Description |
| --- | --- | --- |
| `name` | Yes | Guard name in snake_case, optionally namespaced (e.g., `sufficient_balance`, `treasury/sufficient_balance`). A trailing `_guard` is optional: `sufficient_balance_guard` generates the same class. |
| `parameters` | No | The guard's arguments, as `name` or `name:type`. The type is a JSON Schema type and goes into the property; without one the property accepts any value. |

| Option | Description |
| --- | --- |
| `--no-docs` | Leave out the YARD documentation comments and the commented examples. The schema and the empty `verify` are still generated. |

### Generated guard

Without `--no-docs`:

```ruby
# app/guards/sufficient_balance_guard.rb
# frozen_string_literal: true

# A reusable precondition: passes, or declines with a code from the code catalog.
#
# @example In a service: ends the service with the guard's decline
#   SufficientBalanceGuard.enforce!(account: value, amount: value)
#
# @example Anywhere: true or false
#   SufficientBalanceGuard.passes?(account: value, amount: value)
#
# @see Servus::Guard
class SufficientBalanceGuard < Servus::Guard
  schema arguments: {
    type: 'object',
    required: %w[account amount],
    properties: {
      account: {},
      amount: { type: 'integer' }
    }
  }

  # Servus builds the guard from its arguments schema: each property has a
  # private reader of its name.
  #
  # Returns when the guard passes. When it does not, call `decline` with the
  # full code of an entry in your code catalog (config/servus/codes/),
  # and the data its message interpolates:
  #
  #   return if account.balance >= amount
  #
  #   decline(:"sufficient_balance", data: { balance: account.balance, required: amount })
  def verify
    # TODO: Return when the condition holds, and call decline when it does not
  end
end
```

With no parameters, the schema is `required: []` and `properties: {}`, so the guard takes no arguments. With `--no-docs`, the class holds only the schema and the empty `verify`. A namespaced name nests the class in a module for each part of the namespace: `treasury/sufficient_balance` generates `Treasury::SufficientBalanceGuard` in `app/guards/treasury/sufficient_balance_guard.rb`.

The code in the commented example, `sufficient_balance`, is a placeholder made from the guard's name, grouped by its namespace (`treasury/sufficient_balance` suggests `treasury.sufficient_balance`): use a code from your catalog, such as `treasury.insufficient_funds`, and add the entry if it is new. See [Guards](/features/guards).

### Generated spec

```ruby
# spec/guards/sufficient_balance_guard_spec.rb
# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SufficientBalanceGuard do
  # TODO: Test both outcomes. A declining guard, outside a service, raises
  # Servus::Error from enforce!:
  #
  #   it 'declines when its condition does not hold' do
  #     expect { described_class.enforce!(account: account, amount: amount) }
  #       .to raise_service_error(:"sufficient_balance")
  #   end

  let(:account) { nil } # TODO: Set valid test value
  let(:amount) { nil } # TODO: Set valid test value

  it 'passes' do
    expect(described_class.passes?(account: account, amount: amount)).to be true
  end
end
```

Fill in the `let`s before running it: `nil` breaks a typed property (here `amount: integer`), so `passes?` raises `Servus::InvalidArgumentsError` until it gets a real value. With `--no-docs` the commented decline example is left out. See [Testing Guards](/testing/guards).

### Destroy

```bash
rails d servus:guard sufficient_balance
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
