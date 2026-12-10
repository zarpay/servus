# frozen_string_literal: true

module Proving
  module Tooling
    # =========================================================================
    # Proving::Tooling::VaultsController — guards seen through real routes
    # =========================================================================
    #
    # Features exercised:
    #   - call_service with on.failure for a group (`proving.tooling`), which
    #     covers every code the guards fail with
    #   - A failure the action has no handler for (:record_not_found), raised
    #     as Servus::Failure and rendered by ApiController's rescue_from
    #   - A guard enforced in a controller, outside any service, which raises
    #     Servus::Failure of the guard's kind
    #   - A stream whose guard fails halfway, sent as server-sent events
    class VaultsController < ApiController
      include ActionController::Live

      # GET /proving/tooling/vaults/:vault_id?needed=N
      def show
        call_service(Proving::Tooling::InspectVault::Service, vault: params[:vault_id].to_i, needed: params.fetch(:needed, 0).to_i) do |on|
          on.success { |data| render json: data }
          on.failure(:"proving.tooling") { |error| render json: { error: error.to_h }, status: Servus::Errors.catalog.kinds.status(error.kind) }
        end
      end

      # GET /proving/tooling/vaults/:vault_id/seal
      #
      # No service: the guard is the whole check. Outside a service there is
      # nothing for enforce! to end, so it raises Servus::Failure::Conflict,
      # and ApiController renders it with the kind's status.
      def seal
        Proving::Tooling::SealIntactGuard.enforce!(vault: params[:vault_id].to_i)

        render json: { sealed: false }
      end

      # GET /proving/tooling/vaults/coins?vault_ids[]=1&vault_ids[]=2
      def coins
        counts = call_service(Proving::Tooling::CountCoins::Service, vault_ids: Array(params[:vault_ids]).map(&:to_i))

        stream_sse(counts, event: "count")
      end
    end
  end
end
