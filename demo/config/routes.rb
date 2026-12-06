# =============================================================================
# Routes
# =============================================================================
#
# Every endpoint is thin: each action calls a service with `call_service` and
# says what the outcome renders.
Rails.application.routes.draw do
  # call_service with handlers: one failure answered by the action, the rest by
  # ApiController.
  post "treasury/transfers", to: "treasury/transfers#create"

  # Two services in one action.
  post "treasury/tributes", to: "treasury/transfers#tribute"

  # A controller that gives every failure its own envelope.
  get "citadel/records/:house_id", to: "citadel/records#show"

  # A stream, sent as a response body and as server-sent events.
  get "ledger/vaults/:vault_id/entries", to: "ledger/entries#index"
  get "ledger/vaults/:vault_id/entries/live", to: "ledger/entries#live"

  get "up" => "rails/health#show", as: :rails_health_check
end
