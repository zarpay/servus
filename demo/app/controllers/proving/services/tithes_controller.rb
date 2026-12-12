# frozen_string_literal: true

module Proving
  module Services
    # =========================================================================
    # Proving::Services::TithesController — collect a tithe over HTTP
    # =========================================================================
    #
    # Features exercised:
    #   - A composed service (CollectTithes, which calls PayTithe for each
    #     vault inside one transaction) run from a real route
    #   - `on.decline` with a group, `proving_services.tithe`, which matches
    #     every code under it
    #   - A decline passed through by the composing service reaching the
    #     controller as though PayTithe had been called directly
    #   - A decline the action does not handle (`record_invalid`), and an
    #     `error!` raised by the inner service, both answered by ApiController's
    #     `rescue_from Servus::Error` with the status of their kind
    #
    # POST /proving/services/tithes
    #   { "vaults": [1, 2], "crown_vault": 3, "tithe": 50 }
    class TithesController < ApiController
      def create
        call_service(Proving::Services::CollectTithes::Service, tithe_params) do |on|
          on.complete { |collected| render json: { collected: collected.as_json }, status: :created }

          on.decline(:"proving_services.tithe") do |reason|
            render json: { refused: reason.to_h }, status: :unprocessable_content
          end
        end
      end

      private

      # A JSON body keeps its integers, which is what the schema asks for.
      def tithe_params
        params.permit(:crown_vault, :tithe, vaults: [])
      end
    end
  end
end
