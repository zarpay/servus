# frozen_string_literal: true

module Proving
  module Async
    module ProvisionHost
      # =======================================================================
      # Proving::Async::ProvisionHost::Service — a reaction that takes a record
      # =======================================================================
      #
      # Run by a job when :proving_async_banners_called fires. The quartermaster
      # writes a raven to the house for the rations the host will need, then
      # announces that the host is provisioned, which leads to one more job.
      #
      # Features exercised:
      #   - a record as an argument of a job: ActiveJob writes a House as its
      #     GlobalID and the worker loads it again
      #   - `async do ... end` defaults, which an event's `enqueue` options
      #     override for the job it enqueues
      #   - a service run by a job that emits an event of its own, so the
      #     chain goes service → event → job → service → event → job
      class Service < ApplicationService
        schema(
          arguments: {
            type: "object",
            required: %w[house rations],
            properties: {
              # A House. The schema sees it as JSON (its attributes), so it
              # only asks for an object with an id.
              house: { "type" => "object", "required" => %w[id] },
              rations: { "type" => "integer", "minimum" => 0, "example" => 600 }
            }
          },
          result: {
            type: "object",
            required: %w[house_id rations raven_id],
            properties: {
              house_id: { "$ref" => "#/core/$defs/record_id" },
              rations: { "type" => "integer" },
              raven_id: { "$ref" => "#/core/$defs/record_id" }
            }
          }
        )

        # The service's own defaults. BannersCalledEvent enqueues it on
        # :provisions with priority 3, which win for the jobs it enqueues.
        async do
          queue_as :quartermaster
          queue_with_priority 8
        end

        emits :proving_async_host_provisioned, on: :complete

        def call
          raven = Raven.create!(house: house, message: "#{rations} rations for the host", destination: "the_muster")

          complete(house_id: house.id, rations: rations, raven_id: raven.id)
        end
      end
    end
  end
end
