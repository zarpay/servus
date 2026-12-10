# frozen_string_literal: true

module Proving
  module Http
    module SummonByRaven
      # =======================================================================
      # Proving::Http::SummonByRaven::Service — a summons that can raise
      # =======================================================================
      #
      # Features exercised:
      #   - `error!`, which raises Servus::Failure out of `call` rather than
      #     returning a failed response
      #
      # A raven to a house nobody has heard of is lost. The service raises
      # rather than returning a failure, so a controller's on.failure handlers
      # never see it: call_service raises before it looks at the handlers, and
      # the controller's rescue_from (or Rails) answers.
      class Service < ApplicationService
        schema arguments: {
          type: "object",
          required: %w[house],
          properties: {
            house: { "type" => "string", "example" => "Stark" }
          }
        }

        def call
          error!(:"proving_http.raven.lost") if house == "Unknown"

          success(summoned: house)
        end
      end
    end
  end
end
