# frozen_string_literal: true

module Proving
  module Http
    module Petition
      # =======================================================================
      # Proving::Http::Petition::Service — a petition to the Hand of the King
      # =======================================================================
      #
      # Features exercised:
      #   - An arguments schema that params from a controller must satisfy:
      #     strings, an integer, an array and a nested object
      #   - A default for an argument the client left out
      #   - `decline` with any code of the proving_http catalog
      #   - A nested service call, so a request makes two calls
      #
      # -----------------------------------------------------------------------
      # Why the client picks the verdict
      # -----------------------------------------------------------------------
      #
      # The Proving::Http controllers exist to prove the controller layer, not
      # the Hand's judgement. So the petition carries the verdict it should
      # get: a catalog code under proving_http, or nothing to be granted. That
      # lets one service decline with every kind and every handler shape, through
      # real routes, without a service per code.
      class Service < ApplicationService
        schema arguments: {
          type: "object",
          required: %w[petitioner],
          properties: {
            petitioner: { "type" => "string", "minLength" => 1, "example" => "Ser Davos" },
            plea: { "type" => "string", "default" => "justice" },
            verdict: { "type" => "string", "pattern" => "^proving_http\\." },
            gold: { "type" => "integer", "minimum" => 0 },
            witnesses: { "type" => "array", "items" => { "type" => "string" } },
            seal: {
              "type" => "object",
              "required" => %w[house],
              "additionalProperties" => false,
              "properties" => { "house" => { "type" => "string" } }
            }
          }
        }

        def call
          decline(verdict.to_sym, data: { petitioner: petitioner }) if verdict

          complete(
            petitioner: petitioner,
            plea: plea,
            gold: gold,
            witnesses: witnesses,
            seal: seal,
            # A second call, made inside this one: its causation is this call.
            heard_in: Proving::Http::ReadContext::Service.call.data.to_h
          )
        end
      end
    end
  end
end
