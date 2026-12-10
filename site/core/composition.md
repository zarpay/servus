# Composition

Most non-trivial actions need to invoke other actions. In Servus a service
invokes another service exactly the way anything else does — `.call`, check the
result, decide what happens next:

```ruby
module Treasury
  module TransferAndNotify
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
        transfer = Treasury::TransferGold::Service.call(
          from_account: from_account,
          to_account: to_account,
          gold_dragons: gold_dragons
        )
        return transfer unless transfer.success?

        receipt = Ravens::DispatchReceipt::Service.call(transfer_id: transfer.data.id)
        return receipt unless receipt.success?

        success(transfer_id: transfer.data.id)
      end
    end
  end
end
```

There is one way to invoke a service and one way to handle what it returns. The
whole control flow is on the page: which calls happen, in what order, and what a
failure does to the rest of the method.

## Passing a failure through

`return result unless result.success?` returns the sub-service's failure
`Response` unchanged — same error object, with its `code`, `kind`, message and
data. The outer service's caller receives it as though they had invoked the
sub-service directly, so a `:not_found` failure three services deep still
reaches the controller as a 404.

That's usually what you want. It's worth writing out, because the alternative is
a reader having to know that some other construct decided it for them.

## Handling a failure instead

When the outer service has something to add — a fallback, a retry, an error
specific to its own domain — branch on the result. Here an expired card gets one
more try, with the backup card on file:

```ruby
def call
  result = Payments::ChargeCard::Service.call(card: card, amount: gold_dragons)

  if result.failure? && result.error.matches?(:"payments.card.expired") && backup_card
    result = Payments::ChargeCard::Service.call(card: backup_card, amount: gold_dragons)
  end
  return success(charge_id: result.data.id) if result.success?

  # Let other failures pass through untouched
  result
end
```

To fail with an error of its own instead, the outer service calls `failure`,
which ends it where it is called.

Pass-through and handling share a shape, so moving between them is a one-line
change rather than a switch between two different calling conventions.

## Preconditions belong in guards

Composition is for invoking other services. When you're enforcing a
precondition rather than calling something, write `failure(...) unless ...`, or,
for a rule several services share, a [guard](/features/guards):
`SomeGuard.enforce!(...)` ends the service without any branching at all.

## Driving a service from outside

Controllers, jobs, rake tasks, and consoles aren't services, so they have no
`#call` to return from. In a controller, [`call_service`](/rails/controllers)
covers that boundary:

```ruby
class UsersController < ApplicationController
  def create
    call_service Services::CreateUser::Service, user_params do |on|
      on.success { |data| redirect_to user_path(data.user_id) }
      on.failure(kind: :unprocessable) { |error| @error = error; render :new, status: :unprocessable_entity }
    end
  end
end
```

The action says what each outcome renders, and a failure it does not handle
raises `Servus::Failure`.

Anywhere else — a webhook handler, a rake task — call the service directly and
raise the same way:

```ruby
result = Payments::RecordWebhook::Service.call(event: event)
raise Servus::Failure.for(result) unless result.success?
```

## One way in

A service has a single public entry point: `.call(**args)`. A controller, a job,
an event router, another service — all invoke it identically and all get back
the same `Response`.

There is no second helper that returns `data` and jumps away on failure, and no
chaining method on `Response`. Writing `.call` and an explicit `return` or `raise` costs a line and makes the
control flow something you can see rather than something you have to know.
