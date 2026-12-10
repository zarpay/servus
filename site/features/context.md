# Context

Every service call runs in a context. The context says which chain of work the call belongs to, what led to it, and who is acting. Servus carries it from a call to the services it calls, to the events they emit and to the jobs they enqueue, so a log line, an event or a job can be traced back to the request that started it.

## What the context holds

`Servus.context` returns the context code runs in now, a `Servus::Context`:

| Reader | What it is |
| --- | --- |
| `correlation_id` | Shared by every call, event and job in one chain of work |
| `call_id` | The service call running now |
| `causation_id` | The call or event that enqueued the job this code runs in |
| `actor` | Who is acting, as you set it with `with_context` |
| `attributes` | Your own values, as you set them with `with_context` |

Outside any call and any `with_context` block, every reader is `nil` and `attributes` is `{}`.

The first service called outside a context starts a chain with a new correlation id. The services it calls share that id, each with its own `call_id`:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  def call
    Servus.context.correlation_id  # => "9526b853-..."  the same in every call below
    Servus.context.call_id         # => "d816980d-..."  this call's own
    Ledger::RecordEntry::Service.call(transfer_id: @transfer.id)
    # ...
  end
end
```

## `Servus.with_context`

`Servus.with_context` sets the actor and your own attributes for everything a block calls:

```ruby
Servus.with_context(actor: "gid://treasury/User/7", correlation_id: request_id, tenant: "acme") do
  Treasury::TransferGold::Service.call(from_account: 1, to_account: 2, gold_dragons: 50)
end
```

- `actor:` is who is acting. Servus does not read it. Pick one form and use it everywhere: an id, or a GlobalID string as here.
- `correlation_id:` names the chain. Pass a request id and the request's logs, its services and their events share one id. Without it, the block starts a new correlation, or keeps the one around it.
- Any other keyword is an attribute. Attributes are merged with the ones around the block; a key given again replaces the outer value.

Every service the block calls shares one correlation id, also when the block calls several:

```ruby
Servus.with_context(actor: "gid://treasury/User/7") do
  Treasury::TransferGold::Service.call(from_account: 1, to_account: 2, gold_dragons: 50)
  Treasury::TransferGold::Service.call(from_account: 1, to_account: 3, gold_dragons: 20)
end
# Both calls have the same correlation_id, and Servus.context.actor is "gid://treasury/User/7" in both.
```

Inside a service, read what was set:

```ruby
Servus.context.actor              # => "gid://treasury/User/7"
Servus.context.attributes         # => { tenant: "acme" }
```

`with_context` returns what its block returns, and the context around the block is back once it ends, also when it raises. A nested `with_context` keeps the outer correlation unless it is given one, and keeps the outer actor unless it is given one.

## In a controller

In Rails, set `config.request_context` and every controller action runs in the context it returns, with the request id as its correlation id:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.request_context = -> { { actor: Current.user&.to_global_id&.to_s, tenant_id: Current.tenant&.id } }
end
```

The lambda runs in the controller, after the `before_action` callbacks. Services called from a callback run outside it. See [Request context](/rails/controllers#request-context).

## Values are plain data

The actor and the attributes travel with jobs, so they must be plain data: strings, numbers, booleans, `nil`, symbols, and arrays and hashes of them. Anything else raises `ArgumentError`, naming where it sits:

```ruby
Servus.with_context(actor: current_user) { ... }
# => ArgumentError: Servus.with_context takes plain JSON data; /actor is User: #<User id: 7 ...>
```

Pass an id or a GlobalID string, and find the record where you need it.

## Jobs carry the context

A job enqueued with [`call_async`](/features/async-execution), or by an [event's `enqueue`](/features/event-bus#handling-events), carries the context it was enqueued in. The service it runs is called in that context again: the same correlation id, actor and attributes. Its `causation_id` names the call or the event that enqueued it.

```ruby
Servus.with_context(actor: "gid://treasury/User/7") do
  Treasury::TransferGold::Service.call_async(from_account: 1, to_account: 2, gold_dragons: 50)
end

# On the worker, inside the service:
Servus.context.actor          # => "gid://treasury/User/7"
Servus.context.correlation_id # => the correlation of the code that enqueued it
Servus.context.causation_id   # => the call that enqueued it, or nil when no call was running
```

A job enqueued outside any context starts a correlation of its own when it runs.

## Events carry the context

Each event's [metadata](/features/event-bus#metadata) records the context it was emitted in: its correlation id, the call that emitted it as its cause, the actor and the attributes. Subscribers get it beside the payload, so the payload holds only what the event is about.

## Where it shows

- The [`call.servus`](/features/instrumentation#call-servus) notification carries each call's `call_id`, `parent_call_id` and `correlation_id`.
- An event's [metadata](/features/event-bus#metadata) carries the correlation, cause, actor and attributes.
- A job carries the context to the worker.

The context lives in `ActiveSupport::IsolatedExecutionState`, so it is per thread (or per fiber, if Rails is set to isolate by fiber). A thread you start does not see it. Wrap the thread's work in `Servus.with_context` with the values it needs.
