# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::ApiController — the base of the API-only controllers
    # =========================================================================
    #
    # Features exercised:
    #   - call_service in an ActionController::API controller, which has no
    #     respond_to and no templates
    #   - rescue_from Servus::Failure: one JSON envelope for every failure an
    #     action did not handle, with the status of its kind
    #   - A before_action that sets Current.house, which
    #     config.default_context turns into the actor
    #
    # Servus::InvalidArgumentsError is deliberately NOT rescued here: the
    # specs prove what Rails answers with on its own (a 422).
    class ApiController < ActionController::API
      before_action :find_acting_house

      rescue_from Servus::Failure do |failure|
        render json: { error: failure.error.to_h }, status: failure.status
      end

      private

      # The house named by X-House-Id, or nobody.
      def find_acting_house
        Current.house = House.find_by(id: request.headers["X-House-Id"])
      end

      # The Hand's petition, from top-level params.
      def petition_params
        params.permit(:petitioner, :plea, :verdict)
      end
    end
  end
end
