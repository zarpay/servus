# Controllers

Servus provides controller helpers that eliminate the success/failure branching boilerplate. The Railtie auto-includes `Servus::Helpers::ControllerHelpers` into all controllers — no setup needed.

::: warning Changing in 2.0
`run_service` and `render_service_error` are the 1.x controller API, kept working while 2.0 is built. A later 2.0 phase replaces them with `call_service`. This page describes how they behave today.
:::

## `run_service`

`run_service` calls the service, stores the result in `@result`, and automatically renders a JSON error response on failure. Branch on `@result` afterwards:

```ruby
class Api::V1::TreasuryTransfersController < ApiController
  def create
    run_service(Treasury::TransferGold::Service, transfer_params)
    return unless @result.success?

    render json: @result.data, status: :created
  end

  private

  def transfer_params
    params.permit(:from_account, :to_account, :gold_dragons)
  end
end
```

On failure, the controller renders `error.to_h` with the HTTP status of the error's kind:

```json
// failure(:account_not_found), an entry of kind not_found
// renders with status 404:
{
  "error": {
    "code": "treasury.account_not_found",
    "kind": "not_found",
    "message": "Account not found",
    "data": null
  }
}
```

The status comes from the [kind](/features/error-handling#kinds): `not_found` is a 404, `forbidden` a 403, and so on. The service names what went wrong; it never names a status.

`@result` is always set — on both success and failure. Use it in views, serializers, or anywhere in the request lifecycle after `run_service` is called.

::: tip Orchestrating multiple services
When a controller action needs to call multiple services and coordinate their results, skip `run_service` and call the services directly:

```ruby
def create
  reserve = Treasury::ReserveFunds::Service.call(**reserve_params)
  return render_service_error(reserve.error) unless reserve.success?

  dispatch = Ravens::DispatchReceipt::Service.call(transfer: reserve.data.transfer_id)
  return render_service_error(dispatch.error) unless dispatch.success?

  render json: { reserve: reserve.data, dispatch: dispatch.data }, status: :created
end
```
:::

## Using `@result` in views

On success, `@result` holds the response. Use it in your view or serializer:

```ruby
class Api::V1::TreasuryTransfersController < ApiController
  def create
    run_service(Treasury::TransferGold::Service, transfer_params)
  end

  # app/views/api/v1/treasury_transfers/create.json.jbuilder
  # json.transferred @result.data.transferred
  # json.from_balance @result.data.from_balance
  # json.to_balance @result.data.to_balance
end
```

Or render inline:

```ruby
def create
  run_service(Treasury::TransferGold::Service, transfer_params)
  return unless @result.success?

  render json: @result.data, status: :created
end
```

## `render_service_error`

`run_service` delegates failure rendering to `render_service_error`, which you can override to customize the error response format:

```ruby
class ApplicationController < ActionController::Base
  private

  def render_service_error(error)
    render json: {
      error: {
        type: error.code,
        message: error.message,
        timestamp: Time.current
      }
    }, status: Servus::Errors.catalog.kinds.status(error.kind)
  end
end
```

The default implementation renders `{ error: error.to_h }` with the status of `error.kind`.
