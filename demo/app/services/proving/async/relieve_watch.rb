# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::RelieveWatch — a service whose job name the app owns
    # ===========================================================================
    #
    # Servus names a service's job after the service: this one's would be
    # Proving::Async::RelieveWatchJob. The app already has a hand-written job of
    # that name (app/jobs/proving/async/relieve_watch_job.rb), which is ordinary
    # Rails: `Foo` beside `FooJob`.
    #
    # Servus leaves the app's job alone and logs the conflict. The service still
    # works when called, but `call_async` raises JobNameConflictError at the call
    # site, because a job with no name could be enqueued but never run.
    #
    # Features exercised:
    #   - a generated job named after a class not called Service
    #   - JobNameConflictError against a job that really is in app/jobs
    class RelieveWatch < ApplicationService
      schema arguments: {
        type: "object",
        required: %w[house_id],
        properties: { house_id: { "$ref" => "#/core/$defs/record_id" } }
      }

      def call
        raven = House.find(house_id).ravens.create!(message: "The watch is relieved", destination: "castle_black")
        complete(raven_id: raven.id)
      end
    end
  end
end
