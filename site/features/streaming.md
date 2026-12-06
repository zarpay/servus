# Streaming

A service that streams returns its data a chunk at a time: the rows of a large export, the tokens of a generated reply. The service writes chunks as domain values, and the controller decides how they reach the client.

```ruby
class Reports::LedgerExport::Service < Servus::Base
  schema chunk: {
    type: "object",
    required: %w[id amount],
    properties: { id: { type: "integer" }, amount: { type: "number" } }
  }

  def initialize(range:)
    @range = range
  end

  def call
    failure!(:report_too_large) if @range.count > 366

    stream do |out|
      Ledger.where(date: @range).find_each { |row| out << row.slice(:id, :amount, :memo) }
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
  failure!(:report_too_large) if @range.count > 366   # an ordinary failure response

  stream { |out| ... }
end
```

A failure **during** streaming happens after chunks have been read. `out.fail!` ends the stream there. It takes what [`failure`](/features/error-handling) takes:

```ruby
stream do |out|
  Ledger.where(date: @range).find_each do |row|
    out.fail!(:ledger_locked, data: { locked_at: ledger.locked_at }) if ledger.locked?

    out << row.slice(:id, :amount)
  end
end
```

The reader finds the error on the stream once reading stops:

```ruby
stream = result.data
rows = stream.to_a

stream.failed?  # => true
stream.error    # => #<Servus::Error treasury.ledger_locked (conflict) ...>
```

An exception the service declares with [`rescue_from`](/features/error-handling#rescue-from-—-declarative-exception-handling) fails the stream the same way. Any other exception is raised to whoever is reading.

## Chunk schema

The `chunk` schema describes one chunk. Each chunk is checked as it is written, and one that breaks the schema raises `Servus::InvalidChunkError`.

Checking every chunk of a very large export costs time. `chunk_validation` says how much to check:

```ruby
class Reports::LedgerExport::Service < Servus::Base
  schema chunk: { ... }

  chunk_validation :first
end
```

| Mode | What is checked |
| --- | --- |
| `:all` | Every chunk. The default. |
| `:first` | The first chunk only: enough to catch a wrong shape. |
| `:off` | Nothing. |

Set the default for every service with [`config.chunk_validation`](/rails/configuration).

A stream has no `result` schema. The `chunk` schema takes its place.

## In a controller

A stream arrives in `on.success` like any other data. `stream_body` and `stream_sse` send it. See [Controllers](/rails/controllers) for `call_service`.

### `stream_body`

`stream_body` sends each chunk as part of the response body:

```ruby
def export
  call_service Reports::LedgerExport::Service, report_params do |on|
    on.success { |stream| stream_body stream, as: :csv, filename: "ledger.csv" }
    on.failure(:report_too_large) { |error| redirect_to reports_path, alert: error.message }
  end
end
```

| Option | What it does |
| --- | --- |
| `as: :ndjson` | One JSON document per line. The default. |
| `as: :csv` | One row per chunk, under a header row of the first chunk's keys. Needs the `csv` gem in your Gemfile. |
| `filename:` | Has the browser download the body under that name. |

Pass a block to serialize chunks yourself. `as:` is then the content type:

```ruby
stream_body(stream, as: :text) { |row| "#{row[:id]}\t#{row[:amount]}\n" }
```

A raw body cannot say that it failed. When a stream fails part-way, the body ends there and the failure is logged.

### `stream_sse`

`stream_sse` sends each chunk as a [server-sent event](https://developer.mozilla.org/en-US/docs/Web/API/Server-sent_events). The controller must include `ActionController::Live`:

```ruby
class AssistantController < ApplicationController
  include ActionController::Live

  def reply
    call_service Assistant::Reply::Service, prompt: params[:prompt] do |on|
      on.success { |stream| stream_sse stream, event: "token" }
    end
  end
end
```

Each chunk is one event, named by `event:` and carrying the chunk as JSON. When a stream fails part-way, the client gets one last event named `error`, carrying the error:

```
event: token
data: {"text":"Winter"}

event: error
data: {"code":"assistant.overloaded","kind":"unavailable","message":"Try again shortly","data":null}
```

## What is reported

The call's log lines, timing, events and `call.servus` notification all happen when `call` returns, before the first chunk is read. Reading the stream reports separately, when it ends:

- a log line: `Reports::LedgerExport::Service streamed 1024 chunks`, or `... stream failed after 12 chunks with error: ...`
- a [`stream.servus`](/features/instrumentation#stream-servus) notification, with the chunk count and the error

## Not in a job

`call_async` runs a service in a job, where nothing reads a stream. A service that returns one there raises `Servus::Extensions::Async::Errors::StreamNotReadError`.

## Testing

`Servus::Testing::StreamHelpers` reads streams in specs. See [Testing Services](/testing/services#stream-helpers).

```ruby
result = Reports::LedgerExport::Service.call(range: range)

expect(service_stream_chunks(result)).to all(include(:id, :amount))
```
