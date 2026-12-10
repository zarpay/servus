# Instrumentation

Servus sends an [ActiveSupport notification](https://guides.rubyonrails.org/active_support_instrumentation.html) around every service call, every `call_async`, every event emit and every read of a stream. Subscribe to them to trace, log or measure services.

Servus writes its own [log lines](/features/logging) from these notifications, so `call.servus` is always sent. `enqueue.servus` does no work until something subscribes to it.

## Notifications

| Name | Sent around |
| --- | --- |
| `call.servus` | `Service.call`, including `rescue_from` handling |
| `enqueue.servus` | `Service.call_async` |
| `emit.servus` | Every event emit, from a service's `emits` or an Event class's `emit` |
| `stream.servus` | Each read of a [stream](/features/streaming), from its first value to its end |

## call.servus

| Key | Value |
| --- | --- |
| `service` | The service class |
| `args` | The arguments, filtered with `log_filter_parameters` when it is set |
| `id` | This call's own id |
| `causation_id` | What started this call: the call it was made in, or the call or event that enqueued its job. `nil` for a call nothing started |
| `correlation_id` | Shared by every call and event in the chain (see [Context](/features/context)) |
| `outcome` | One symbol for how the call ended (see below) |
| `response` | The `Servus::Response`, when the call returns one |
| `code`, `kind` | The failure's code and kind, for a failure; `nil` otherwise |
| `duration_ms` | How long the call took, in milliseconds, on the monotonic clock |
| `db_queries`, `db_cached_queries` | How many SQL queries the call ran, and how many of them the query cache answered. Only with ActiveRecord |
| `db_runtime_ms` | How long those queries took, in milliseconds. Only with ActiveRecord |
| `exception`, `exception_object` | Set by ActiveSupport when the call raises |

`id`, `causation_id` and `correlation_id` are there from the start of the call, so a subscriber's `start` sees them. `outcome`, `response`, `code`, `kind`, `duration_ms` and the database figures are set when the call ends.

The database figures come from ActiveRecord's own counters, the ones behind the `ActiveRecord: 1.8ms (5 queries, 1 cached)` part of Rails' request log line. They include the queries of the calls this call makes, so a caller's count is never lower than its nested calls'. Without ActiveRecord the keys are not set.

### Records in arguments

`args` never holds a record. An ActiveRecord record is shown as its class and id, such as `"Account#1"` (`"Account#new"` before it is saved), and a relation as `"Account(relation)"`. A value object, a `Data` or a `Struct`, is shown as its hash. So a subscriber can send `args` to a tracer or a log as they are, without loading or leaking every column.

### Outcomes

| Outcome | When |
| --- | --- |
| `:success` | The response is a success |
| `:failure` | A failure response: `failure`, a guard's `enforce!`, or an exception that `rescue_from` handles |
| `:exception` | An exception raised out of the call, or a `throw` through it |

When a schema check fails, the outcome is `:exception` and `exception_object` tells you which check failed:

| Error | When |
| --- | --- |
| `Servus::InvalidArgumentsError` | The arguments failed their schema |
| `Servus::InvalidResultError` | The result (or failure data) failed its schema |
| `Servus::InvalidEventError` | An emitted event's payload failed its schema |

All three are subclasses of `ValidationError`, so `rescue ValidationError` and `rescue_from ValidationError` still catch them.

## stream.servus

Sent when a stream is read, which is after the `call.servus` of the call that returned it.

| Key | Value |
| --- | --- |
| `service` | The service class |
| `written` | How many values were written |
| `error` | The `Servus::Error` the stream failed with, or `nil` |
| `exception`, `exception_object` | Set by ActiveSupport when reading raises |

## enqueue.servus

| Key | Value |
| --- | --- |
| `service` | The service class |
| `args` | The service arguments, filtered like `call.servus` |
| `job` | What `perform_later` returned |

## emit.servus

| Key | Value |
| --- | --- |
| `payload` | The event payload |
| `metadata` | The event's [`Servus::Events::Metadata`](/features/event-bus#metadata): its `id`, `name`, `correlation_id`, `causation_id`, `actor` and the rest |

Inside `emit.servus`, each event is also sent as `servus.events.<event name>`, with the same `{ payload:, metadata: }`. That is what [`Bus.subscribe_all`](/features/event-bus#subscribing) listens to.

Both are sent when the event is emitted, so an event a service emits is sent inside that service's `call.servus`, and a tracer nests the emit span under the call span.

## Subscribing

```ruby
ActiveSupport::Notifications.subscribe('call.servus') do |event|
  payload = event.payload
  StatsD.measure("servus.call", payload[:duration_ms], tags: ["service:#{payload[:service].name}", "outcome:#{payload[:outcome]}"])
end
```

### A call tree

`causation_id` links each call to what started it, and `correlation_id` groups every call of one request or job. A subscriber can write one structured line per call and rebuild the tree from them:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.logging = false # this subscriber replaces Servus's own lines
end

ActiveSupport::Notifications.subscribe('call.servus') do |event|
  payload = event.payload
  Rails.logger.info(
    {
      service: payload[:service].name,
      id: payload[:id],
      causation_id: payload[:causation_id],
      correlation_id: payload[:correlation_id],
      outcome: payload[:outcome],
      code: payload[:code],
      duration_ms: payload[:duration_ms],
      args: payload[:args]
    }.to_json
  )
end
```

A nested call ends before the call around it, so its line comes first. A job carries the correlation to the worker (see [Context](/features/context#jobs-carry-the-context)), so the calls a job makes share the correlation of the code that enqueued it, and their `causation_id` is the call or event that enqueued the job. An event's `metadata.causation_id` and `metadata.id` fit the same tree.
