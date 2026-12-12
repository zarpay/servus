# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::OpenGateController — a controller with no acting house
    # =========================================================================
    #
    # Features exercised:
    #   - config.default_context in a controller that never sets Current:
    #     the actor is nil, the attributes and correlation id are still set
    #   - A regular ActionController::Base controller
    #
    # The gate of the Red Keep is open to anyone. Nothing here reads
    # X-House-Id, so a header naming a house changes nothing.
    class OpenGateController < ApplicationController
      # GET /proving/http/open_gate
      def show
        render json: { during: call_service(Proving::Http::ReadContext::Service).to_h,
                       request_id: request.request_id }
      end
    end
  end
end
