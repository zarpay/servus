# frozen_string_literal: true

module Proving
  module Async
    module Herald
      # =========================================================================
      # Proving::Async::Herald::Service — says who sent it
      # =========================================================================
      #
      # A herald announces who sent him, and on whose behalf. Its result is the
      # context it ran in, so a spec can see what a job carried to the worker.
      # When asked to, it sends a herald of its own in the background, which
      # makes a chain of jobs.
      #
      # Features exercised:
      #   - Servus.context inside a service called directly, and in a job
      #   - call_async from inside a service: the job's cause is this call
      #   - a record (the House) as an argument: ActiveJob writes it as a
      #     GlobalID, and the worker finds it again
      class Service < ApplicationService
        schema(
          arguments: {
            type: "object",
            required: %w[house],
            properties: {
              house: { "type" => "object", "required" => %w[id] },
              # How many more heralds to send after this one, each from the job
              # of the one before.
              onward: { "type" => "integer", "minimum" => 0, "example" => 0 }
            }
          },
          result: {
            type: "object",
            required: %w[house_name context],
            properties: {
              house_name: { "type" => "string" },
              context: { "type" => "object" }
            }
          }
        )

        async { queue_as :heralds }

        def call
          self.class.call_async(house: house, onward: onward - 1) if onward.to_i.positive?

          complete(house_name: house.name, context: Servus.context.to_h)
        end
      end
    end
  end
end
