# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::RescuingController — rescue_from in a regular controller
    # =========================================================================
    #
    # Features exercised:
    #   - call_service in an ActionController::Base controller
    #   - rescue_from Servus::Failure, and rescue_from a kind's subclass
    #     declared after it, which Rails tries first
    #   - rescue_from the subclass of a kind this app's catalog adds
    #   - rescue_from Servus::InvalidArgumentsError, giving the client a body
    #     of this app's own in place of Rails's 422 page
    #   - error! raised by a service: on.failure never sees it
    class RescuingController < ApplicationController
      rescue_from Servus::Failure do |failure|
        render json: { error: failure.error.to_h, rescued_as: "failure" }, status: failure.status
      end

      # Declared later, so Rails tries it before the general one above.
      rescue_from Servus::Failure::NotFound do |failure|
        render plain: "Not found: #{failure.message}", status: failure.status
      end

      # A kind this app adds in config/servus/errors/proving_http.yml.
      rescue_from Servus::Failure::OathBroken do |failure|
        render json: { error: failure.error.to_h, rescued_as: "oath_broken" }, status: failure.status
      end

      # The message lists what the schema refused. It is the client's input, so
      # it is safe to show; this app still gives it a code of its own.
      rescue_from Servus::InvalidArgumentsError do |exception|
        render json: { error: { code: "invalid_arguments", message: exception.message } },
               status: :unprocessable_content
      end

      # POST /proving/http/rescuing/petitions
      def petition
        call_service(Proving::Http::Petition::Service, params.permit(:petitioner, :verdict, :gold)) do |on|
          on.success { |data| render json: { granted: data.as_json }, status: :created }
        end
      end

      # GET /proving/http/rescuing/summons/:house
      #
      # The handler below never runs. error! raises inside the service, so
      # call_service has no response to give the handlers: the failure goes
      # straight to rescue_from.
      def summon
        call_service(Proving::Http::SummonByRaven::Service, house: params[:house]) do |on|
          on.success { |data| render json: { summons: data.as_json } }
          on.failure(:"proving_http.raven.lost") { render json: { handled_by: "handler" } }
        end
      end
    end
  end
end
