# frozen_string_literal: true

# =============================================================================
# Routes — Proving::Http, the controller layer proven through real routes
# =============================================================================
#
# Drawn from config/routes.rb with `draw(:proving_http)`. Each controller is
# under app/controllers/proving/http/ and its spec under
# spec/requests/proving_http/.
scope "proving/http", module: "proving/http", as: "proving_http" do
  # Every kind's status: answered by rescue_from (API) and by Rails (Base).
  get "kinds/:kind", to: "kinds#show", as: :kind
  get "summons/:house", to: "kinds#summon", as: :summons
  get "plain/kinds/:kind", to: "plain_kinds#show", as: :plain_kind
  get "plain/summons/:house", to: "plain_kinds#summon", as: :plain_summons
  get "plain/petitions", to: "plain_kinds#petition", as: :plain_petitions

  # on.complete and on.decline in every shape.
  %w[judge judge_all fallback_first optional value silent accept misspelt unknown_kind].each do |action|
    post "handlers/#{action}", to: "handlers##{action}", as: "handlers_#{action}"
  end

  # rescue_from in an ActionController::Base controller.
  post "rescuing/petitions", to: "rescuing#petition", as: :rescuing_petitions
  get "rescuing/summons/:house", to: "rescuing#summon", as: :rescuing_summons

  # Strong params into an arguments schema.
  post "petitions", to: "petitions#create", as: :petitions
  post "petitions/bribed", to: "petitions#bribed", as: :bribed_petitions
  post "petitions/unpermitted", to: "petitions#unpermitted", as: :unpermitted_petitions

  # config.default_context.
  get "context", to: "context#show", as: :context
  get "open_gate", to: "open_gate#show", as: :open_gate

  # Streams: server-sent events, and a body read after the action.
  get "watch", to: "watch#show", as: :watch
  get "watch_log", to: "watch_log#show", as: :watch_log
end
