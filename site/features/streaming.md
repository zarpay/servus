# Streaming

A service that streams returns its data a value at a time: the rows of a large export, the tokens of a generated reply. The service writes plain values, not serialized text, and the controller decides how they reach the client.

```ruby
class Reports::LedgerExport::Service < Servus::Base
  schema(
    arguments: {
      type: "object",
      required: %w[range],
      properties: { range: {} }
    },
    stream: {
      type: "object",
      required: %w[id amount],
      properties: { id: { type: "integer" }, amount: { type: "number" } }
    }
  )

  def call
    failure(:"reports.too_large") if range.count > 366

    stream do |out|
      Ledger.where(date: range).find_each { |row| out << row.slice(:id, :amount, :memo) }
    end
  end
end
```

`stream` returns a successful response whose data is a `Servus::Stream`. The block does not run when `call` does. It runs when the stream is read, so a stream nobody reads does no work.

```ruby
result = Reports::LedgerExport::Service.call(range: range)

result.success?  # => true
result.data      # => #<Servus::Stream>
result.data.each { |row| puts row[:amount] }   # the block runs now
```

A stream is `Enumerable`, so `map`, `first(10)` and `lazy` work on it.

## Failing

A failure **before** `stream` is an ordinary failure. Nothing has been sent yet, so the caller handles it like any other:

```ruby
def call
  failure(:"reports.too_large") if range.count > 366   # an ordinary failure response

  stream { |out| ... }
end
```

A failure **during** streaming happens after values have been read. [`failure`](/features/error-handling) inside the `stream` block ends the stream there. A [guard's](/features/guards) `enforce!` that fails in the block does the same:

```ruby
stream do |out|
  Ledger.where(date: range).find_each do |row|
    failure(:"treasury.ledger_locked", data: { locked_at: ledger.locked_at }) if ledger.locked?

    out << row.slice(:id, :amount)
  end
end
```

The reader finds the error on the stream once reading stops:

```ruby
stream = result.data
rows = stream.to_a

stream.error  # => #<Servus::Error treasury.ledger_locked (locked) ...>
```

An exception the service declares with [`rescue_from`](/features/error-handling#rescue-from-—-declarative-exception-handling) fails the stream the same way, when its block calls `failure` or it has `use:`. A block that returns a `success` cannot end a stream, so the exception is raised to the reader. Any other exception is raised to whoever is reading.

An exception raised by the code reading the stream reaches that code as itself. It leaves the service's block as an exception, so a transaction around the writes rolls back:

```ruby
stream do |out|
  ActiveRecord::Base.transaction do
    rows.each do |row|
      row.update!(exported: true)
      out << row.slice(:id, :amount)   # the reader raises here
    end
  end                                  # the updates roll back
end
```

## Context

The block runs in the context of the call that returned the stream, however late the stream is read. A controller's `stream_body` is read after the action has returned, and the block still sees the request's actor, attributes and correlation id. Its `causation_id` is the call that returned the stream, so calls and events made in the block join that call's tree.

## Stream schema

The `stream` schema describes one value of the stream. A value that breaks it raises `Servus::InvalidStreamError` as it is written.

By default only the first value is checked. That catches a wrong shape without paying for a check on every row of a large export. `stream_validation` changes how much is checked:

```ruby
class Assistant::Reply::Service < Servus::Base
  schema stream: { type: "object", required: ["text"] }

  stream_validation :all
end
```

| Mode | What is checked |
| --- | --- |
| `:first` | The first value only. The default. |
| `:all` | Every value. |
| `:off` | Nothing. |

Set the default for every service with [`config.stream_validation`](/rails/configuration).

A stream has no `result` schema. The `stream` schema takes its place.

## In a controller

A stream arrives in `on.success` like any other data. `stream_body` and `stream_sse` send it. See [Controllers](/rails/controllers) for `call_service`.

### `stream_body`

`stream_body` sends each value as part of the response body. The block turns one value into the text sent for it, and `content_type:` says what the body is:

```ruby
def export
  call_service Reports::LedgerExport::Service, report_params do |on|
    on.success do |stream|
      stream_body(stream, content_type: "text/csv") { |row| CSV.generate_line(row.values) }
    end

    on.failure(:"reports.too_large") { |error| redirect_to reports_path, alert: error.message }
  end
end
```

Servus has no formats of its own. Lines of JSON are one more block:

```ruby
stream_body(stream, content_type: "application/x-ndjson") { |row| "#{row.to_json}\n" }
```

Headers are yours to set as in any action, such as a `Content-Disposition` that has the browser download the body.

A raw body cannot say that it failed. When a stream fails part-way, the body ends there and the failure is logged.

### `stream_sse`

`stream_sse` sends each value as a [server-sent event](https://developer.mozilla.org/en-US/docs/Web/API/Server-sent_events). The controller must include `ActionController::Live`:

```ruby
class LedgerExportsController < ApplicationController
  include ActionController::Live

  def show
    call_service Reports::LedgerExport::Service, report_params do |on|
      on.success { |stream| stream_sse stream, event: "row" }
    end
  end
end
```

Each value is one event, named by `event:`. A Hash or any other non-String value is sent as JSON. A String is sent as it is, one `data:` line for each of its lines, as Rails' `SSE#write` does.

When a stream fails part-way with a catalog failure (`failure`, a guard, or a `rescue_from`), the client gets one last event named `error`, carrying the error:

```
event: row
data: {"id":1,"amount":50}

event: error
data: {"code":"treasury.ledger_locked","kind":"locked","message":"The ledger is locked","data":{"locked_at":"2026-12-10T09:00:00Z"}}
```

An exception the service does not declare ends the events with no `error` event. The client cannot tell it from a clean end. Rails logs the exception, and `stream.servus` carries it as `exception_object`.

## What is reported

The call's log lines, timing, events and `call.servus` notification all happen when `call` returns, before the first value is read. Reading the stream reports separately, when it ends:

- a log line: `Reports::LedgerExport::Service streamed 1024 values`, or `... stream failed after 12 values with error: ...`
- a [`stream.servus`](/features/instrumentation#stream-servus) notification, with the value count and the error

## Testing

A stream is `Enumerable`, so a service spec reads it directly:

```ruby
stream = Reports::LedgerExport::Service.call(range: range).data

expect(stream.to_a).to all(include(:id, :amount))
expect(stream.error).to be_nil
```

For actions that send server-sent events, see [`sse_events`](/testing/services#stream-helpers).
