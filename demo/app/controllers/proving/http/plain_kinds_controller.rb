# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::PlainKindsController — every kind, answered by Rails
    # =========================================================================
    #
    # Features exercised:
    #   - call_service in a regular ActionController::Base controller
    #   - No rescue_from at all: Rails answers an unhandled Servus::Error
    #     with the status of its kind, because the railtie registered every
    #     kind's subclass in ActionDispatch::ExceptionWrapper.rescue_responses
    #   - Servus::InvalidArgumentsError answered by Rails with a 422
    #
    # What the body is depends on Rails, not Servus: the debug page while
    # requests are local, and the public error page (or a small JSON body for
    # a JSON request) in production.
    class PlainKindsController < ApplicationController
      # GET /proving/http/plain/kinds/:kind
      #
      # The petition always declines, so call_service always raises: the action
      # needs nothing after it.
      def show
        call_service(Proving::Http::Petition::Service,
                     petitioner: "Ser Davos", verdict: "proving_http.kinds.#{params[:kind]}")
      end

      # GET /proving/http/plain/summons/:house
      def summon
        summons = call_service(Proving::Http::SummonByRaven::Service, house: params[:house])

        render json: { summons: summons.as_json }
      end

      # GET /proving/http/plain/petitions?gold=...
      #
      # A query string is all Strings, so a `gold` of "10" breaks the schema's
      # integer: Servus::InvalidArgumentsError, which Rails answers with a 422.
      def petition
        petition = call_service(Proving::Http::Petition::Service, params.permit(:petitioner, :gold))

        render json: { petition: petition.as_json }
      end
    end
  end
end
