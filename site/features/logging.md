# Logging

Servus automatically logs every service call with its arguments, outcome, and duration. No instrumentation code needed in your services.

The lines come from a log subscriber to Servus's [notifications](/features/instrumentation): `call.servus`, `stream.servus` and `emit.servus`. Turn them off with `config.logging = false` when your application logs or traces from those notifications itself (see [Turning the lines off](#turning-the-lines-off)).

## What gets logged

Every call logs a line when it starts and one when it finishes:

### Successful call

```
INFO  Calling Treasury::TransferGold::Service with args: {:from_account=>1, :to_account=>2, :gold_dragons=>50}
INFO  Treasury::TransferGold::Service succeeded in 0.013s
```

A call that ran database queries says how many, and how long they took, nested calls included:

```
INFO  Treasury::TransferGold::Service succeeded in 0.012s (5 queries, 1.8ms db)
```

### Business failure

```
INFO  Calling Treasury::TransferGold::Service with args: {:from_account=>1, :to_account=>1, :gold_dragons=>50}
WARN  Treasury::TransferGold::Service failed in 0.008s with error: treasury.same_account: Cannot transfer to the same account
```

A failed [guard](/features/guards) is logged the same way, with the guard's code and message.

With queries, the counts come before the error:

```
WARN  Treasury::TransferGold::Service failed in 0.004s (1 query, 0.3ms db) with error: treasury.insufficient_funds: Only 50 gold dragons available
```

### Validation error

```
ERROR Treasury::TransferGold::Service validation error: Invalid arguments for Treasury::TransferGold::Service: value at `/gold_dragons` is not an integer
```

### Event emission

```
INFO  [0870c262-e622-4256-bc18-b17d57915365] Event :gold_transferred_event (0.4ms) {:transferred=>50, :from_balance=>950, :to_balance=>550}
```

The bracketed value is the event's id, `metadata.id`, for finding the event in other subscribers (see [Metadata](/features/event-bus#metadata)). The duration is how long the event took to dispatch. Inside a database transaction the line is written when the event is dispatched, once the transaction [commits](/features/event-bus#events-wait-for-the-commit).

### Stream

A [stream](/features/streaming) logs once more when it has been read:

```
INFO  Reports::LedgerExport::Service streamed 2 values
WARN  Reports::LedgerExport::Service stream failed after 1 values with error: treasury.ledger_unavailable: The ledger is unavailable. Try again shortly
```

### Records in arguments

A record in the arguments is logged as its class and id, never every column it holds:

```
INFO  Calling Treasury::TransferGold::Service with args: {:from_account=>"Account#1", :to_account=>"Account#2", :gold_dragons=>50}
```

A record not yet saved shows as `"Account#new"`, and a relation as `"Account(relation)"`. The [`call.servus`](/features/instrumentation#records-in-arguments) arguments are shown the same way.

### Uncaught exception

```
ERROR Treasury::TransferGold::Service uncaught exception: ActiveRecord::RecordNotFound - Couldn't find Account with 'id'=999
```

An exception that `rescue_from` turns into a response is not logged here: its response is logged like any other, as a `succeeded` or `failed` line.

## Log levels

| Outcome | Level | When |
| --- | --- | --- |
| Call started | `info` | Every call, with arguments |
| Success | `info` | Call completed successfully, with duration and, when it ran queries, their count and time |
| Business failure | `warn` | `failure(...)` called or a guard's `enforce!` failed, with the error's code, message and duration |
| Event emission | `info` | Event emitted via `emits` or an Event class's `emit`, with payload and duration |
| Stream read | `info` | A stream finished, with how many values it wrote |
| Stream failure | `warn` | A stream failed, with how many values it wrote and the error |
| Validation error | `error` | Schema validation failed (arguments, result, or an emitted event's payload) |
| Uncaught exception | `error` | Exception raised out of `call` that no `rescue_from` declares |

## Logger configuration

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.logger = SemanticLogger[Servus]
end
```

Left unset, Servus uses `Rails.logger` when Rails is loaded, otherwise `Logger.new($stdout)`. `Servus.logger` returns whichever applies.

Control the log level through Rails configuration:

```ruby
# config/environments/production.rb
config.log_level = :warn  # Hides info-level call and success logs
```

## Turning the lines off

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.logging = false # default: true
end
```

With `logging` off, Servus writes none of the lines on this page. The notifications are still sent, so a subscriber of your own can write the lines you want, in the shape your logs use. See [A call tree](/features/instrumentation#a-call-tree) for one. Lines a service writes itself with `logger` are not affected.

## Per-service loggers

`Servus::Base.logger` is inherited down the service tree. Assign one to a base class and it covers every service below it:

```ruby
class Treasury::ApplicationService < Servus::Base
  self.logger = SemanticLogger[Treasury]
end
```

Unassigned classes inherit from the class above them, up to `Servus.logger`. Assigning `nil` returns a class to what it inherits.

A host service calling an engine service logs under the host, and the engine service under the engine, in the same call chain — including from a thread the host spawned.

To add to the configured logger rather than replace it, build from `Servus.logger`. `SemanticLogger::Logger#tagged` without a block returns a child logger carrying the tags on every line, keeping the app's appenders, level, and format:

```ruby
self.logger = Servus.logger.tagged(engine: 'treasury')
```

```
INFO [engine: treasury] Treasury::TransferGold::Service succeeded in 0.013s
```

Event emission and schema override lines go to `Servus.logger`. Neither belongs to a service.

## Custom logging inside services

The automatic logging covers the lifecycle — call, outcome, duration. Inside `call`, `logger` is the service class's logger:

```ruby
def call
  logger.info("Transferring #{@gold_dragons} gold dragons from #{from_account.id} to #{to_account.id}")

  from_account.withdraw!(@gold_dragons)
  to_account.deposit!(@gold_dragons)

  success(transferred: @gold_dragons, from_balance: from_account.balance, to_balance: to_account.balance)
end
```

## Sensitive data

Arguments are logged verbatim at `info` level. To keep credentials (tokens, passwords, auth hashes) out of your logs, configure `log_filter_parameters` — matching values are replaced with `[FILTERED]`:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.log_filter_parameters = [
    :passw, :email, :secret, :token, :_key, :crypt, :salt,
    :certificate, :otp, :ssn, :cvv, :cvc
  ]
end
```

```
INFO  Calling Sessions::Resolve::Service with args: {:token=>"[FILTERED]"}
```

The option accepts the same notations as `ActiveSupport::ParameterFilter`: partial-match strings/symbols, regexps, and procs. It defaults to `[]` — no filtering — so it's entirely opt-in, and it works in any Ruby app, not just Rails.

Rails users can simply reuse their app's request-log filtering as the value, so Servus's argument logging matches it exactly (Rails' `filter_parameters` only applies to Servus logs if you assign it here — it isn't picked up automatically):

```ruby
config.log_filter_parameters = Rails.application.config.filter_parameters
```

Rails loads initializers alphabetically, so `config/initializers/filter_parameter_logging.rb` runs before `servus.rb` — any `filter_parameters += [...]` additions are included.

Other options for production:

1. Set the log level to `:warn` to suppress argument logging entirely
2. Pass IDs instead of full objects: `Service.call(user_id: 1)` not `Service.call(user: user_object)`. A record is logged as its class and id, but any other object is logged with `inspect`.
