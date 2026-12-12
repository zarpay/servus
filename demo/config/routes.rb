# =============================================================================
# Routes
# =============================================================================
#
# Every endpoint is thin: each action calls a service with `call_service` and
# says what the outcome renders.
Rails.application.routes.draw do
  # call_service with handlers: one decline answered by the action, the rest by
  # ApiController.
  post "treasury/transfers", to: "treasury/transfers#create"

  # Two services in one action.
  post "treasury/tributes", to: "treasury/transfers#tribute"

  # A controller that gives every decline its own envelope.
  get "citadel/records/:house_id", to: "citadel/records#show"

  # A stream, sent as a response body and as server-sent events.
  get "ledger/vaults/:vault_id/entries", to: "ledger/entries#index"
  get "ledger/vaults/:vault_id/entries/live", to: "ledger/entries#live"
  get "ledger/vaults/:vault_id/entries/feed", to: "ledger/entries#feed"

  # A handler's value, an optional step, and a handler that ends the action.
  post "ledger/vaults/:vault_id/postings", to: "ledger/postings#create"

  # Two services in order: the second only runs after the first completes.
  post "citadel/houses/:house_id/summons", to: "citadel/summons#create"

  # No handlers and no rescue_from: the view reads @result and Rails answers
  # declines with the status of their kind.
  get "citadel/houses/:house_id", to: "citadel/houses#show"

  # respond_to inside the handlers.
  post "treasury/payments", to: "treasury/payments#create"

  # call_service with no params, with permitted params, and one handler for
  # several declines.
  get "iron_bank/terms", to: "iron_bank/loans#terms"
  post "iron_bank/loans", to: "iron_bank/loans#create"

  # The controller layer, proven through real routes: config/routes/proving_http.rb.
  draw(:proving_http)
  # Proving::Services: a composed service behind a controller.
  post "proving/services/tithes", to: "proving/services/tithes#create"

  # Proving::Async: a request whose work goes on in jobs.
  post "proving/async/musters", to: "proving/async/musters#create"
  post "proving/async/heralds", to: "proving/async/musters#herald"

  # Proving::Tooling: guards through real routes (see spec/proving/tooling).
  namespace :proving do
    namespace :tooling do
      get "vaults/coins", to: "vaults#coins"
      get "vaults/:vault_id", to: "vaults#show"
      get "vaults/:vault_id/seal", to: "vaults#seal"
      get "seals/:vault_id", to: "seals#show"
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
