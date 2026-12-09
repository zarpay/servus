# Instrumentation

Servus sends an [ActiveSupport notification](https://guides.rubyonrails.org/active_support_instrumentation.html) around every service call, every `call_async`, every event emit and every read of a stream. Subscribe to them to trace, log or measure services.

`call.servus` and `enqueue.servus` do no work until something subscribes to them, so they cost nothing when unused.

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
| `response` | The `Servus::Response`, when the call returns one |
| `outcome` | One symbol for how the call ended (see below) |
| `exception`, `exception_object` | Set by ActiveSupport when the call raises |

### Outcomes

| Outcome | When |
| --- | --- |
| `:success` | The response is a success |
| `:failure` | A failure response that is not a guard: `failure`, or an exception that `rescue_from` handles |
| `:guard` | A guard failed |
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
| `event` | The event name, a symbol |
| `payload` | The event payload |

Inside `emit.servus`, each emit is also sent as `servus.events.<event name>` with the payload alone, which is what [`Bus.subscribe_all`](/features/event-bus#instrumentation) listens to.

An event a service emits is sent inside that service's `call.servus`, so a tracer nests the emit span under the call span.

## Subscribing

```ruby
ActiveSupport::Notifications.subscribe('call.servus') do |event|
  Rails.logger.info(
    "#{event.payload[:service].name} #{event.payload[:outcome]} in #{event.duration.round(1)}ms"
  )
end
```
