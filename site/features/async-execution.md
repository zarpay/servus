# Async Execution

`.call_async` enqueues a service through ActiveJob. The service runs the same lifecycle — validation, logging, events — the only difference is when and where.

## Basic usage

```ruby
Treasury::TransferGold::Service.call_async(
  from_account: crown_account.id,
  to_account: night_watch_account.id,
  gold_dragons: 50
)
```

The service is enqueued immediately and executed by a worker. `call_async` returns the enqueued job, not a `Response` — the service hasn't run yet.

## Scheduling one call

`call_async` takes only the service's arguments. To schedule one call — a queue, a delay, a priority — call `set` first and `call_async` on what it returns:

```ruby
Treasury::TransferGold::Service.set(queue: :critical, priority: 10, wait: 5.minutes).call_async(
  from_account: 1,
  to_account: 2,
  gold_dragons: 50
)
```

| Option | What it does |
| --- | --- |
| `queue:` | Route to a specific queue (e.g., `:critical`, `:low_priority`) |
| `priority:` | Set job priority (adapter-dependent) |
| `wait:` | Delay execution by a duration (e.g., `5.minutes`) |
| `wait_until:` | Schedule execution for a specific time |

These are the options of ActiveJob's own `set(...).perform_later`. `set` raises `ArgumentError` for any other option. Because the scheduling options never travel with the arguments, a service may have an argument called `queue` or `wait` of its own.

## Arguments must be serializable

ActiveJob serializes the arguments. Strings, numbers, booleans, `nil`, Symbols, Times, Hashes and Arrays of them arrive as themselves. A saved record goes as its GlobalID and is loaded again when the job runs:

```ruby
Treasury::TransferGold::Service.call_async(
  from_account: crown_account,        # saved: sent as its GlobalID
  to_account: night_watch_account.id, # or pass the id
  gold_dragons: 50
)
```

- A record deleted before the job runs makes the job raise `ActiveJob::DeserializationError`.
- An unsaved record, or a value ActiveJob cannot serialize such as a Proc, is refused at the call site with `Servus::Extensions::Async::Errors::JobEnqueueError`.

`call_async` does not check the arguments against the schema. They are checked when the job runs, which raises `Servus::InvalidArgumentsError` there.

::: tip lazily resolvers
This is where [`lazily`](/features/lazy-resolvers) helps. Declare `lazily :from_account, finds: Account` and the service accepts either an instance (sync) or an ID (async) — same code, both paths.
:::

## One service, both paths

The service itself doesn't know or care whether it was called synchronously or asynchronously. There's no `if async?` branching, no separate job class with its own logic, no risk of the two paths drifting apart. The business logic lives in one place and runs the same way regardless of how it was invoked.

This means you can develop and test a service synchronously — fast feedback, easy debugging — and then switch a call site to `.call_async` when you're ready to move it to the background. Nothing inside the service changes.

## A named job per service

Servus generates a dedicated ActiveJob class for each service, named after it. For `Treasury::TransferGold::Service` the job is `Treasury::TransferGold::ServiceJob` — a sibling constant in the service's namespace. This means your background dashboard (Sidekiq, GoodJob, …) shows a meaningful, per-service job name instead of one generic class for every job in the system, so per-queue metrics, retries, and log filtering all line up with the service that actually ran.

You never write or reference these classes yourself — they're created for you when the service is defined.

### When the name is already taken

`Foo` alongside a hand-written `FooJob` is ordinary Rails, so Servus does not overwrite a job constant the application already owns. Your class stays exactly as you wrote it, and Servus logs a warning naming the service and the constant it skipped.

The service still works synchronously — it just has no *named* job, and ActiveJob serializes jobs by class name. Calling `call_async` on it (directly or through an event `enqueue`) raises `Servus::Extensions::Async::Errors::JobNameConflictError` at the call site, rather than enqueueing a job no worker could ever resolve. If you want that service in the background, rename either the service or your job so the two stop colliding.

## Per-service job configuration

Use the `async` block to configure a service's job — queue, priority, retries, and anything else ActiveJob supports:

```ruby
class Treasury::TransferGold::Service < Servus::Base
  async do
    queue_as :critical
    queue_with_priority 10
    retry_on Gringotts::Timeout, wait: 5.seconds, attempts: 3
    discard_on ActiveJob::DeserializationError
  end
end
```

The block is evaluated in the job class's own context, so anything you'd normally write in an ActiveJob subclass — `queue_as`, `queue_with_priority`, `retry_on`, `discard_on`, `around_perform`, and friends — works exactly as it does there.

These settings are the job's class-level defaults. Options given to `set` are layered on top for that one call, so `set(queue:)` wins over `queue_as`:

```ruby
# Runs on :critical by default (from the async block above)…
Treasury::TransferGold::Service.call_async(from_account: 1, to_account: 2, gold_dragons: 50)

# …but this one call is routed to :low_priority instead
Treasury::TransferGold::Service.set(queue: :low_priority).call_async(
  from_account: 1,
  to_account: 2,
  gold_dragons: 50
)
```

## Configuring a family of services

A service's job subclasses its parent service's job, so `async` on a base service configures every service beneath it. A service's own `async` overrides what it inherits, the way any ActiveJob subclass overrides its parent:

```ruby
class ApplicationService < Servus::Base
  async do
    queue_as :within_10_minutes
    retry_on Net::OpenTimeout, attempts: 3
  end
end

# Runs on :within_10_minutes and retries timeouts, from ApplicationService
class Reports::Rebuild::Service < ApplicationService; end

# Runs on :within_10_seconds, and still retries timeouts
class Console::Reply::Service < ApplicationService
  async do
    queue_as :within_10_seconds
  end
end
```

A service that nothing configures runs on ActiveJob's default queue (`config.active_job.default_queue_name`).

## How it works

`call_async` enqueues the service's named job with just the service arguments — the job class itself already identifies which service to run. When the worker picks it up, it calls `Service.call(**args)`, and the full lifecycle runs exactly as if you had called `.call` directly.

```ruby
args = { from_account: 1, to_account: 2, gold_dragons: 50 }

# These two are functionally identical — the second just runs later
Treasury::TransferGold::Service.call(**args)
Treasury::TransferGold::Service.call_async(**args)
```

The job also carries the [context](/features/context#jobs-carry-the-context) it was enqueued in: the service runs on the worker with the same correlation id, actor and attributes, and its call's cause, the `causation_id` in its `call.servus` payload, is the call that enqueued it.

::: warning Workers must eager-load
Because a job is serialized by its class name, the worker process has to be able to resolve that name. Servus defines each service's job when the service class loads, and backfills any service that loaded before ActiveJob did, so under Rails' production eager-loading (the default) every job exists at boot. If you run workers with eager-loading off, make sure the service gets referenced before its jobs run.
:::

## Error behavior

Business failures (`failure(...)`) don't trigger ActiveJob retries — the job completes successfully, it just returns a failure `Response`. Since there's no caller waiting for the response, failures are visible through logs and events.

An exception the service raises, `error!`'s `Servus::Failure` included, fails the job. ActiveJob tries it again only for the exceptions `retry_on` names in the service's `async` block; a queue backend such as Sidekiq may also retry a failed job by its own settings. Use `rescue_from` to turn an exception into a failure instead:

```ruby
class Service < Servus::Base
  async do
    retry_on Net::OpenTimeout, attempts: 3   # tried again by ActiveJob
  end

  # Not tried again: a failure Response
  rescue_from Timeout::Error, use: :"treasury.ledger_unavailable"
end
```

`call_async` raises `Servus::Extensions::Async::Errors::JobEnqueueError` only when the job cannot be enqueued (`ActiveJob::EnqueueError` or `ActiveJob::SerializationError`). Under the `:inline` adapter the service runs inside `call_async`, and an exception it raises reaches the caller as itself.
