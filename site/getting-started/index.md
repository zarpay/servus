# Quick Start

## Installation

Add Servus to your Gemfile:

```ruby
gem 'servus'
```

```bash
bundle install
```

In a Rails application, the install generator writes a starter [code catalog](/features/code-catalog) and an initializer:

```bash
rails g servus:install
```

Requires Ruby 3.3+ and ActiveSupport 8.0+. Rails integration is automatic via Railtie; Servus core works in any Ruby application, though has more features enabled in Rails.

## Generate a service

Generate the service scaffold with the arguments it will accept:

```bash
rails g servus:service treasury/transfer_gold from_account to_account gold_dragons

=> create app/services/treasury/transfer_gold/service.rb
=> create spec/services/treasury/transfer_gold/service_spec.rb
```

## A basic service

A Servus service inherits from `Servus::Base`, declares its arguments in a schema, defines `call`, and calls `complete(...)` to return a `Response`.

```ruby
# app/services/treasury/transfer_gold/service.rb
module Treasury
  module TransferGold
    class Service < Servus::Base
      schema arguments: {
        type: "object",
        required: ["from_account", "to_account", "gold_dragons"],
        properties: {
          from_account: { type: "object" },
          to_account: { type: "object" },
          gold_dragons: { type: "integer", minimum: 1 }
        }
      }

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
  end
end
```

Even at a basic level, a few conventions matter:

**One module, one service.** Each service lives in its own namespaced module with a `Service` class at the root. Callers run it only through `.call` — this treats the service as an internal API with a standard contract for its inputs (arguments) and outputs (response).

**Arguments come from the schema.** A service does not write `initialize`. Each property of the `arguments` schema becomes a keyword argument and a private reader (`gold_dragons`), and the schema checks every call before `call` runs. See [Arguments](/core/service-objects#arguments).

**One `Servus::Base` per namespace.** The `Service` class is the only class in the module that inherits from `Servus::Base`. It's where the runtime wraps `call` and provides the functionality covered throughout the docs.

## Calling the service

Every service is called with `.call` and keyword arguments:

```ruby
result = Treasury::TransferGold::Service.call(
  from_account: crown_account,
  to_account: night_watch_account,
  gold_dragons: 50
)
```

Servus automatically logs every call with timing:

```
Calling Treasury::TransferGold::Service with args: {:from_account=>#<Account id: 1>, :to_account=>#<Account id: 2>, :gold_dragons=>50}
Treasury::TransferGold::Service completed in 13.2ms
```

## Reading the result

Every service returns a `Response` with the same shape — `completed?`, `data`, and `reason`. Any hash passed to `complete(...)` is deeply wrapped in a `DataObject`, so nested values are accessible as methods at any depth.

```ruby
puts result.completed?          # => true
puts result.data.transferred  # => 50
puts result.data.from_balance # => 950
puts result.data.to_balance   # => 550
puts result.reason             # => nil
```

| Method | Returns |
| --- | --- |
| `result.completed?` | `true` or `false` |
| `result.data` | A `DataObject` wrapping the completed payload, read with dot accessors |
| `result.reason` | `nil` when it completes, a `Servus::Reason` when it declines |

This is Servus at its simplest — but there's much more. Schema validation, guards, events, async execution, lazy resolvers, and declarative error handling all layer onto the same interface. The core stays the same: one class, one `.call`, one response.