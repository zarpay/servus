# frozen_string_literal: true

module Proving
  module Async
    module SendRaven
      # =======================================================================
      # Proving::Async::SendRaven::Service — the end of every chain
      # =======================================================================
      #
      # Sends one raven. Every Proving::Async event that wants a raven sent
      # enqueues this service; it is the last link of the chains the specs
      # follow, so its result also says which context it ran in.
      #
      # Features exercised:
      #   - a service that only ever runs in a job
      #   - an argument called `queue`: every keyword of `call_async` is an
      #     argument of the service, and scheduling goes through `set`
      #   - Servus.context read inside a job's service
      class Service < ApplicationService
        schema(
          arguments: {
            type: "object",
            required: %w[house_id message],
            properties: {
              house_id: { "$ref" => "#/core/$defs/record_id" },
              message: { "type" => "string", "example" => "The host marches at dawn" },
              # Which rookery queue the raven waits in. It is the service's
              # own data, written on the raven, and has nothing to do with the
              # ActiveJob queue the job runs on.
              queue: { "type" => "string", "example" => "rookery" }
            }
          },
          result: {
            type: "object",
            required: %w[raven_id context],
            properties: {
              raven_id: { "$ref" => "#/core/$defs/record_id" },
              # What Servus.context held while the raven was sent.
              context: { "type" => "object" }
            }
          }
        )

        async { queue_as :proving_ravens }

        def call
          raven = Raven.create!(
            house: House.find(house_id),
            message: message,
            destination: queue || "kings_landing",
            dispatched_at: Time.current
          )

          complete(raven_id: raven.id, context: Servus.context.to_h)
        end
      end
    end
  end
end
