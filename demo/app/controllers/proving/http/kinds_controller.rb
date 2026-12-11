# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::KindsController — every kind, answered by rescue_from
    # =========================================================================
    #
    # Features exercised:
    #   - call_service with no block: a decline raises Servus::Error
    #   - ApiController's rescue_from Servus::Error answering with the
    #     status of the kind, for every kind the catalog has
    #   - error! in a service, raised through call_service
    #
    # GET /proving/http/kinds/:kind declines with proving_http.kinds.<kind>,
    # which is of that kind.
    class KindsController < ApiController
      # GET /proving/http/kinds/:kind
      #
      # The petition always declines, so call_service always raises: the action
      # needs nothing after it.
      def show
        call_service(Proving::Http::Petition::Service,
                     petitioner: "Ser Davos", verdict: "proving_http.kinds.#{params[:kind]}")
      end

      # GET /proving/http/summons/:house
      #
      # The service raises with error! for an unknown house. call_service
      # raises it on, and ApiController answers.
      def summon
        summons = call_service(Proving::Http::SummonByRaven::Service, house: params[:house])

        render json: { summons: summons.as_json }
      end
    end
  end
end
