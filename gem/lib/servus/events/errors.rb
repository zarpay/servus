# frozen_string_literal: true

module Servus
  module Events
    # Errors raised while resolving or enqueueing event invocations. They are
    # configuration problems, so they are raised, never returned as a
    # {Servus::Reason}.
    module Errors
      # Base class for every event invocation error.
      class Error < StandardError; end

      # Raised when an invocation cannot be enqueued because ActiveJob is not
      # loaded. Only +enqueue+ declarations need a job backend.
      class AsyncBackendMissingError < Error
        class << self
          # @param service [Class] the service that could not be enqueued
          # @return [AsyncBackendMissingError]
          def for(service)
            new(
              "Cannot enqueue #{service} from an event: ActiveJob is not loaded. " \
              'Event invocation is always asynchronous and runs through ActiveJob. ' \
              'Require active_job, or remove the enqueue declaration.'
            )
          end
        end
      end

      # Raised when a service has no name. ActiveJob resolves a job by its class
      # name, so a +Class.new(Servus::Base)+ must be assigned to a constant
      # before it can be enqueued.
      class AnonymousServiceError < Error
        class << self
          # @param service [Class] the anonymous service
          # @return [AnonymousServiceError]
          def for(service)
            new(
              "Cannot generate a job class for #{service.inspect}: it is anonymous. " \
              'ActiveJob resolves jobs by class name, so a service must be assigned ' \
              'to a constant before it can be enqueued.'
            )
          end
        end
      end
    end
  end
end
