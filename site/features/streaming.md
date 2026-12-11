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
    decline(:"reports.too_large") if range.count > 366

    stream do |out|
      Ledger.where(date: range).find_each { |row| out << row.slice(:id, :amount, :memo) }
    end
  end
end
```

`stream` returns a completed response whose data is a `Servus::Stream`. The block does not run when `call` does. It runs when the stream is read, so a stream nobody reads does no work.

```ruby
result = Reports::LedgerExport::Service.call(range: range)

result.completed?  # => true
result.data        # => #<Servus::Stream>
result.data.each { |row| puts row[:amount] }   # the block runs now
```

A stream is `Enumerable`, so `map`, `first(10)` and `lazy` work on it.

## Declining

A decline **before** `stream` is an ordinary decline. Nothing has been sent yet, so the caller handles it like any other:

```ruby
def call
  decline(:"reports.too_large") if range.count > 366   # an ordinary declined response

  stream { |out| ... }
end
```

A decline **during** streaming happens after values have been read. [`decline`](/features/error-handling) inside the `stream` block ends the stream there. A [guard's](/features/guards) `enforce!` that declines in the block does the same:

```ruby
stream do |out|
  Ledger.where(date: range).find_each do |row|
    decline(:"treasury.ledger_locked", data: { locked_at: ledger.locked_at }) if ledger.locked?

    out << row.slice(:id, :amount)
  end
end
```

The reader finds the reason on the stream once reading stops:

```ruby
stream = result.data
rows = stream.to_a

stream.reason # => #<Servus::Reason treasury.ledger_locked (locked) ...>
```

An exception the service declares with [`rescue_from`](/features/error-handling#rescue-from-—-declarative-exception-handling) declines the stream the same way, when its block calls `decline` or it has `use:`. A block that returns a `complete` cannot end a stream, so the exception is raised to the reader. Any other exception is raised to whoever is reading.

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

A stream arrives in `on.complete` like any other data. `stream_body` and `stream_sse` send it. See [Controllers](/rails/controllers) for `call_service`.

### `stream_body`

`stream_body` sends each value as part of the response body. The block turns one value into the text sent for it, and `content_type:` says what the body is:

```ruby
def export
  call_service Reports::LedgerExport::Service, report_params do |on|
    on.complete do |stream|
      stream_body(stream, content_type: "text/csv") { |row| CSV.generate_line(row.values) }
    end

    on.decline(:"reports.too_large") { |reason| redirect_to reports_path, alert: reason.message }
  end
end
```

Servus has no formats of its own. Lines of JSON are one more block:

```ruby
stream_body(stream, content_type: "application/x-ndjson") { |row| "#{row.to_json}\n" }
```

Headers are yours to set as in any action, such as a `Content-Disposition` that has the browser download the body.

A raw body cannot say that it declined. When a stream declines part-way, the body ends there and the decline is logged.

### `stream_sse`

`stream_sse` sends each value as a [server-sent event](https://developer.mozilla.org/en-US/docs/Web/API/Server-sent_events). The controller must include `ActionController::Live`:

```ruby
class LedgerExportsController < ApplicationController
  include ActionController::Live

  def show
    call_service Reports::LedgerExport::Service, report_params do |on|
      on.complete { |stream| stream_sse stream, event: "row" }
    end
  end
end
```

Each value is one event, named by `event:`. A Hash or any other non-String value is sent as JSON. A String is sent as it is, one `data:` line for each of its lines, as Rails' `SSE#write` does.

When a stream declines part-way (`decline`, a guard, or a `rescue_from`), the client gets one last event named `decline`, carrying the reason:

```
event: row
data: {"id":1,"amount":50}

event: decline
data: {"code":"treasury.ledger_locked","kind":"locked","message":"The ledger is locked","data":{"locked_at":"2026-12-10T09:00:00Z"}}
```

An exception the service does not declare ends the events with no `decline` event. The client cannot tell it from a clean end. Rails logs the exception, and `stream.servus` carries it as `exception_object`.

## What is reported

The call's log lines, timing, events and `call.servus` notification all happen when `call` returns, before the first value is read. Reading the stream reports separately, when it ends:

- a log line: `Reports::LedgerExport::Service streamed 1024 values`, or `... stream declined after 12 values with reason: ...`
- a [`stream.servus`](/features/instrumentation#stream-servus) notification, with the value count and the reason

## Testing

A stream is `Enumerable`, so a service spec reads it directly:

```ruby
stream = Reports::LedgerExport::Service.call(range: range).data

expect(stream.to_a).to all(include(:id, :amount))
expect(stream.reason).to be_nil
```

For actions that send server-sent events, see [`sse_events`](/testing/services#stream-helpers).
