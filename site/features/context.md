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

## The default context

`config.default_context` is the context work runs in when none was carried. It is off until you set it:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.default_context = -> { { actor: Current.user&.to_global_id&.to_s, tenant_id: Current.tenant&.id } }
end
```

The lambda takes no arguments and returns a Hash for `with_context`: `actor:`, an optional `correlation_id:`, and any other keys as attributes. Servus runs it at the two places work starts:

| Where | When | Correlation id |
| --- | --- | --- |
| Around a controller action | every action, after the `before_action` callbacks | the request id |
| Around a Servus job's `perform` | only for a job enqueued outside any context: by a scheduler, a console or a rake task | the job id |

A job enqueued inside a context, such as during a request, carries that context and the lambda does not run for it. A Hash that names a `correlation_id` wins over the request or job id.

The lambda runs inside the controller or the job, so it can use that object's methods as well as `Current`. A lambda used for both should read `Current`, or tell them apart:

```ruby
config.default_context = lambda do
  { actor: Current.user&.to_global_id&.to_s, via: is_a?(ActionController::Metal) ? "api" : "job" }
end
```

A service called from a `before_action` or `after_action` callback runs outside it. Code that starts work anywhere else, a script for example, uses `with_context` itself. See [Controllers](/rails/controllers#default-context) for the controller side.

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
