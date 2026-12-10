---
layout: home
hero:
  name: Servus
  text: A disciplined service-object pattern for Ruby and Rails
  tagline: Most mature Rails apps grow a services/ directory. Servus gives each service the same shape — one entrypoint, one response object, and opt-in layers for validation, guards, events, and async.
  actions:
    - theme: brand
      text: Start with Quick Start
      link: /getting-started/
    - theme: alt
      text: Explore Core Concepts
      link: /core/service-objects
---

## What a service looks like

A Servus service is a Ruby class that inherits from `Servus::Base`, declares its arguments in a schema, defines `call`, and returns a `Response`.

```ruby
module Treasury
  module TransferGold
    class Service < Servus::Base
      # The arguments, checked before call, and the result, checked after
      schema(
        arguments: {
          type: "object",
          required: ["from_account", "to_account", "gold_dragons"],
          properties: {
            from_account: { type: ["integer", "object"] },
            to_account: { type: ["integer", "object"] },
            gold_dragons: { type: "integer", minimum: 1 }
          }
        },
        result: {
          type: "object",
          required: ["transferred", "from_balance", "to_balance"],
          properties: {
            transferred: { type: "number" },
            from_balance: { type: "number" },
            to_balance: { type: "number" }
          }
        }
      )

      # Fire an event for Event classes to pick up
      emits :gold_transferred_event, on: :success

      # Accept an Account instance or an ID — resolve lazily
      lazily :from_account, finds: Account
      lazily :to_account, finds: Account

      def call
        # Business failure — ends the service with a Response the caller can handle
        failure(:"treasury.same_account") if transferring_to_self?

        # Guard — a rule other services share; ends the service with its failure
        SufficientBalanceGuard.enforce!(account: from_account, amount: gold_dragons)

        from_account.withdraw!(gold_dragons)
        to_account.deposit!(gold_dragons)

        # Success — wrapped in a DataObject with accessor methods
        success(
          transferred: gold_dragons,
          from_balance: from_account.balance,
          to_balance: to_account.balance
        )
      end

      private

      def transferring_to_self?
        from_account == to_account
      end
    end
  end
end
```

## What's happening here

There's a lot on that page — here's what each piece does, with links to the relevant docs.

| Piece | What it does | Docs |
| --- | --- | --- |
| `< Servus::Base` | The base class. Wraps your `call` method with validation, logging, event dispatch, and error handling. | [Service Objects](/core/service-objects) |
| `lazily :from_account, finds: Account` | The argument accepts an `Account` instance or an id; the service resolves whichever is passed. | [Lazy Resolvers](/features/lazy-resolvers) |
| `schema(arguments:, result:)` | JSON Schema for the arguments (checked before `call`) and the result (after). The arguments schema is where a service declares what it takes: each property becomes a private reader, such as `gold_dragons`. Here it also rejects decimals and amounts below 1. | [Schema Validation](/features/schema-validation) |
| `emits :gold_transferred_event, on: :success` | Fires an event on successful completion for Event classes to pick up. | [Event Bus](/features/event-bus) |
| `SufficientBalanceGuard.enforce!(...)` | A guard: a precondition several services share, written once as a class. Ends the service with the guard's failure if it doesn't hold. | [Guards](/features/guards) |
| `failure(...)` and `success(...)` | The two ways a service ends. `call` returns `success`; `failure` ends the service where it is called, with a code from the [error catalog](/features/error-catalog). Both produce a `Response` the caller can branch on. | [Responses](/core/responses) |

Callers get a single, predictable shape:

```ruby
result = Treasury::TransferGold::Service.call(from_account: 1, to_account: 2, gold_dragons: 50)

puts result.success?          # => true
puts result.data.transferred  # => 50
puts result.data.from_balance # => 950
puts result.data.to_balance   # => 550

# Business failure
result = Treasury::TransferGold::Service.call(from_account: 1, to_account: 1, gold_dragons: 50)

puts result.success?       # => false
puts result.error.message  # => "Cannot transfer to the same account"
```

The same service runs inline through `.call` or through ActiveJob via [`.call_async`](/features/async-execution).

## How to read this

The handbook moves outward from the basics:

- **Getting Started** — a minimum service and the mental model behind it
- **Core Concepts** — services, the call chain, responses, composition
- **Features** — schema validation, error handling and the error catalog, streaming, async, logging, instrumentation, events, guards, lazy resolvers
- **Rails Integration** — controllers, generators, configuration, autoloading
- **Testing** — testing services, guards, and events with the RSpec matchers
- **Reference** — generators, the example error catalog, and the manifest

## The running example

Most examples come from RavenPay, a fictional treasury and messaging system. Using one running example keeps the vocabulary consistent across services, events, guards, and async work.
