# frozen_string_literal: true

module Proving
  module Async
    module CrossNarrowSea
      # =======================================================================
      # Proving::Async::CrossNarrowSea::Service — retry_on and discard_on
      # =======================================================================
      #
      # Sends a raven to Braavos. The sea is stormy: each crossing that fails
      # loses a raven, and the crossing succeeds once `storms` ravens have been
      # lost. The lost ravens are rows in the database, so a job that is tried
      # again knows how many storms it has already met.
      #
      # Features exercised:
      #   - `async do ... end` with `retry_on` and `discard_on`, run by real
      #     jobs: a job that fails and then succeeds, a job that runs out of
      #     attempts, and a job that is discarded
      #   - a failure (not an exception) in a job: the job finishes, and
      #     ActiveJob does not try it again
      class Service < ApplicationService
        # How many times a job is run before a storm is let through.
        ATTEMPTS = 3

        schema arguments: {
          type: "object",
          required: %w[house_id storms],
          properties: {
            house_id: { "$ref" => "#/core/$defs/record_id" },
            # How many crossings fail before one gets through.
            storms: { "type" => "integer", "minimum" => 0, "example" => 2 },
            # Archers on the walls: the raven never arrives, however often
            # it is sent.
            archers: { "type" => "boolean", "example" => false },
            # No ship sails: a failure, which ends the job without a retry.
            becalmed: { "type" => "boolean", "example" => false }
          }
        }

        async do
          queue_as :narrow_sea
          retry_on StormAtSea, wait: 0, attempts: ATTEMPTS
          discard_on RavenShotDown
        end

        def call
          house = House.find(house_id)
          decline(:"proving_async.crossing_refused") if becalmed

          lost = house.ravens.where(destination: "the_narrow_sea").count
          if lost < storms
            house.ravens.create!(message: "Lost in storm #{lost + 1}", destination: "the_narrow_sea")
            raise StormAtSea, "storm #{lost + 1} of #{storms}"
          end

          raise RavenShotDown, "archers on the walls of Braavos" if archers

          raven = house.ravens.create!(message: "Safe in Braavos", destination: "braavos", dispatched_at: Time.current)
          complete(raven_id: raven.id, storms_met: lost)
        end
      end
    end
  end
end
