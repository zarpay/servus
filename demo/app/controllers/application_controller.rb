# =============================================================================
# ApplicationController
# =============================================================================
#
# Servus's `call_service` is mixed into every controller by the railtie's
# `on_load(:action_controller)` hook. Nothing needs including here.
#
# This app is an API harness, so its controllers inherit from ApiController,
# which is an ActionController::API. See app/controllers/api_controller.rb.
class ApplicationController < ActionController::Base
  allow_browser versions: :modern
end
