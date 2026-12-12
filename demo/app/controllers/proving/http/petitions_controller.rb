# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::PetitionsController — strong params into a schema
    # =========================================================================
    #
    # Features exercised:
    #   - call_service given permitted ActionController::Parameters: a nested
    #     object and an array among them
    #   - The service's arguments schema checking what strong params let
    #     through: a 422 for a value of the wrong type
    #   - params.require: a missing root is a 400 before any service runs
    #   - Permitting a key the schema does not list, and passing params that
    #     were never permitted
    #
    # Strong params decide which keys reach the service; the schema decides
    # whether their values are right. Neither does the other's job.
    class PetitionsController < ApiController
      # POST /proving/http/petitions
      def create
        call_service(Proving::Http::Petition::Service, strong_params) do |on|
          on.complete { |data| render json: { petition: data.as_json }, status: :created }
        end
      end

      # POST /proving/http/petitions/bribed
      #
      # A controller bug: it permits `bribe`, which the service's schema does
      # not list. The service refuses an argument it does not know with
      # ArgumentError, as Ruby does for an unknown keyword.
      def bribed
        call_service(Proving::Http::Petition::Service, strong_params.merge(bribe: params.dig(:petition, :bribe)))
      end

      # POST /proving/http/petitions/unpermitted
      #
      # A controller bug: params that were never permitted. call_service turns
      # them into a Hash, which ActionController::Parameters refuses to do.
      def unpermitted
        call_service(Proving::Http::Petition::Service, params.require(:petition))
      end

      private

      def strong_params
        params.require(:petition).permit(:petitioner, :plea, :verdict, :gold, witnesses: [], seal: [:house])
      end
    end
  end
end
