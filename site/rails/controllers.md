# Controllers

`call_service` calls a service from a controller action. The action says what each outcome renders; Servus never renders anything itself. The Railtie includes `Servus::Controller` in every controller, so there is nothing to set up.

```ruby
class Api::V1::TreasuryTransfersController < ApiController
  def create
    call_service Treasury::TransferGold::Service, transfer_params do |on|
      on.complete { |data| render json: data, status: :created }
      on.decline(:"treasury.insufficient_funds") do |reason|
        render json: { reason: reason.to_h }, status: :unprocessable_entity
      end
    end
  end

  private

  def transfer_params
    params.permit(:from_account, :to_account, :gold_dragons)
  end
end
```

## What `call_service` does

| Outcome | What happens | `call_service` returns |
| --- | --- | --- |
| Completed, no `on.complete` | Nothing: the action carries on | the data |
| Completed, `on.complete` | The handler runs with the data | the handler's value |
| Declined, a handler matches | The handler runs with the reason | the handler's value |
| Declined, no handler matches | Raises `Servus::Error` | — |

**A handler that renders ends the action.** Once a handler has rendered or redirected, the code after `call_service` does not run. `after_action` callbacks still do.

`@result` always holds the whole `Response`, for views and anything later in the request.

### In a callback

`call_service` works in a `before_action` too. A handler that renders stops the callback chain, as any render in a callback does, so the action does not run. `call_service` returns the handler's value, and the rest of the callback carries on:

```ruby
before_action :verify_token

def verify_token
  @bearer = call_service Tokens::Verify::Service, token: bearer_token do |on|
    on.decline { head :unauthorized }
  end
end
```

The [default context](#default-context) runs around the action alone, so a service called from a callback is outside it.

## Complete

With no `on.complete`, a completed call leaves the action alone. Rails renders the action's template as usual, and the view reads `@result`:

```ruby
def show
  call_service Accounts::Fetch::Service, id: params[:id]
end

# app/views/accounts/show.html.erb
# <%= @result.data.account.name %>
```

`call_service` returns the data, so an action can also use it directly:

```ruby
def show
  account = call_service Accounts::Fetch::Service, id: params[:id]

  render json: AccountSerializer.new(account)
end
```

## Decline

`on.decline` names the declines a handler is for: full codes, groups, or `kind:`. Handlers are tried in the order they are written and the first match wins, like `rescue` clauses:

```ruby
call_service Payments::Charge::Service, charge_params do |on|
  on.complete { |data| redirect_to receipt_path(data.receipt_id) }

  on.decline(:"payments.card.refused") { |reason| ... }  # a code
  on.decline(:"payments.card")         { |reason| ... }  # a group: every code under it
  on.decline(kind: :payment_required)  { |reason| ... }  # a kind
  on.decline                           { |reason| ... }  # any decline
end
```

A name is matched with [`reason.matches?`](/features/error-handling#the-reason). `kind:` takes one kind or an array of them, and a handler with both names and `kind:` matches either. With no names and no `kind:`, the handler matches every decline.

Names are checked against the catalog when the handlers are declared. A name that is neither a code nor a group raises `Servus::Codes::UnknownCodeError`, and an unknown kind raises `ArgumentError`, so a typo raises the first time the action runs. The handlers are declared before the service runs, so the action raises before the service writes anything.

### Declines the action does not handle

A decline no handler matches raises `Servus::Error`. So the handlers an action declares are the declines it has something to say about, and every other decline is handled in one place.

Each [kind](/features/error-handling#kinds) has its own subclass, such as `Servus::Error::NotFound`, and Rails knows its status. Left alone, an unhandled decline behaves like any Rails exception with a status: `ActiveRecord::RecordNotFound` gives a 404 page, and so does a `not_found` decline.

```ruby
def show
  call_service Accounts::Fetch::Service, id: params[:id]
  # a not_found decline raises, and the user sees the 404 page
end
```

An API that wants one JSON shape for every decline declares it once, with plain Rails:

```ruby
class ApiController < ActionController::API
  rescue_from Servus::Error do |error|
    render json: { reason: error.reason.to_h }, status: error.status
  end
end
```

`error.reason` is the [reason](/features/error-handling#the-reason), `error.status` is the HTTP status of its kind and `error.response` is the declined `Response`.

### Optional steps

A decline handler that does not render makes a step optional. `call_service` returns the handler's value and the action carries on:

```ruby
def show
  @account  = call_service Accounts::Fetch::Service, id: params[:id]
  @activity = call_service(Activity::Recent::Service, account_id: @account.id) { |on| on.decline { [] } }
end
```

The decline is still logged.

## Formats

Handlers are ordinary controller code, so HTML, Turbo Streams and JSON all work the way they do in any action:

```ruby
def create
  call_service Accounts::Open::Service, account_params do |on|
    on.complete do |data|
      respond_to do |format|
        format.html { redirect_to account_path(data.account_id), notice: "Account opened" }
        format.json { render json: data, status: :created }
      end
    end

    on.decline(kind: :unprocessable) do |reason|
      @reason = reason

      respond_to do |format|
        format.html         { render :new, status: :unprocessable_entity }
        format.turbo_stream { render :form_errors, status: :unprocessable_entity }
      end
    end
  end
end
```

When a decline handler's `respond_to` has no branch for the request's format, the decline raises as if it had no handler. Above, a JSON request that declines with an `unprocessable` reason raises `Servus::Error`.

## Several services in one action

Each `call_service` handles its own declines, and returns the data the next one needs:

```ruby
def create
  reserve = call_service Treasury::ReserveFunds::Service, reserve_params do |on|
    on.decline(:"treasury.insufficient_funds") { |reason| @reason = reason; render :new, status: :unprocessable_entity }
  end

  receipt = call_service Ravens::DispatchReceipt::Service, transfer_id: reserve.transfer_id

  redirect_to transfer_path(reserve.transfer_id), notice: "Sent by raven #{receipt.raven_id}"
end
```

A decline in the second step does not undo the first. When steps must complete or decline together, [compose them in a service](/core/composition) and call that one service from the controller.

## Streaming

A service that streams hands `on.complete` a stream. `stream_body` sends it as the response body and `stream_sse` as server-sent events:

```ruby
call_service Reports::LedgerExport::Service, report_params do |on|
  on.complete do |stream|
    stream_body(stream, content_type: "text/csv") { |row| CSV.generate_line(row.values) }
  end
end
```

See [Streaming](/features/streaming#in-a-controller). The stream's block runs in the action's context, also when Rack reads a `stream_body` after the action has returned.

## Default context

`config.default_context` runs every action in a [context](/features/context): who is acting, and attributes of your own, for every service the action calls, the events they emit and the jobs they enqueue. It is off until you set it:

```ruby
# config/initializers/servus.rb
Servus.configure do |config|
  config.default_context = -> { { actor: Current.user&.to_global_id&.to_s, tenant_id: Current.tenant&.id } }
end
```

The lambda takes no arguments and runs inside the controller, so it can call the controller's methods and read `Current`. It returns a Hash for [`Servus.with_context`](/features/context#servus-with-context): `actor:`, an optional `correlation_id:`, and any other keys as attributes. The request id (`request.request_id`) is the correlation id unless the Hash names one, so a request's log lines, its services and their events share it.

It runs around the action alone, after the `before_action` callbacks, which is where `Current.user` is usually set. A service called from a `before_action` or an `after_action` runs outside it. Prefer ids or GlobalID strings to records: the values travel with jobs, and a record may be deleted before a job runs.

The same lambda runs for a Servus job enqueued outside any context, and again as an event is emitted and as a job is made. See [The default context](/features/context#the-default-context).

## Invalid arguments

A service called with arguments that break its [arguments schema](/features/schema-validation) raises `Servus::InvalidArgumentsError`. Rails answers it with a 422, since the request carried the bad input.

## Testing

A request spec sees an unhandled decline the way a user does. Rails' default test environment (`config.action_dispatch.show_exceptions = :rescuable`) answers it with the status of its kind:

```ruby
get account_path(id: 0)

expect(response).to have_http_status(:not_found)
```

To assert on the decline itself, let the exception out of the request by setting `show_exceptions` to `:none` for the spec, then use `raise_service_error`:

```ruby
around do |example|
  shown = Rails.application.env_config["action_dispatch.show_exceptions"]
  Rails.application.env_config["action_dispatch.show_exceptions"] = :none
  example.run
ensure
  Rails.application.env_config["action_dispatch.show_exceptions"] = shown
end

it "raises for a not_found decline" do
  expect { get account_path(id: 0) }.to raise_service_error(kind: :not_found)
end
```

See [Testing Services](/testing/services#raise-service-error).
