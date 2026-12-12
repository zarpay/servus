# frozen_string_literal: true

module Proving
  module Tooling
    # =========================================================================
    # Proving::Tooling::SealsController — a guard's decline with no rescue
    # =========================================================================
    #
    # Features exercised:
    #   - Servus::Error reaching Rails unhandled: the railtie told Rails the
    #     status of each Servus::Error subclass, so the error page has the kind's
    #     status (409 for :conflict) rather than a 500
    #
    # It inherits ActionController::API directly, so ApiController's
    # rescue_from does not apply.
    class SealsController < ActionController::API
      # GET /proving/tooling/seals/:vault_id
      def show
        Proving::Tooling::SealIntactGuard.enforce!(vault: params[:vault_id].to_i)

        head :no_content
      end
    end
  end
end
