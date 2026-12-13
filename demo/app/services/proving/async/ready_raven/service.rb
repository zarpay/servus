# frozen_string_literal: true

module Proving
  module Async
    module ReadyRaven
      # =======================================================================
      # Proving::Async::ReadyRaven::Service — data that becomes arguments
      # =======================================================================
      #
      # Readies a raven and announces it. The event it emits has no payload
      # block, so the payload is the call's data, and the Event class's
      # `enqueue` has no block either, so that data is the next service's
      # arguments. Nothing in between names a single key.
      #
      # Features exercised:
      #   - `emits` with the default on: :complete payload, result.data
      #   - that payload passed through an `enqueue` with no block
      class Service < ApplicationService
        schema(
          arguments: {
            type: "object",
            required: %w[house_id message],
            properties: {
              house_id: { "$ref" => "#/core/$defs/record_id" },
              message: { "type" => "string", "example" => "The host marches at dawn" }
            }
          },
          result: {
            type: "object",
            required: %w[house_id message],
            properties: {
              house_id: { "$ref" => "#/core/$defs/record_id" },
              message: { "type" => "string" }
            }
          }
        )

        emits :raven_readied_event, on: :complete

        def call
          complete(house_id: house_id, message: message)
        end
      end
    end
  end
end
