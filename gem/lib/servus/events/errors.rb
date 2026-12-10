# frozen_string_literal: true

module Servus
  module Events
    # Errors raised while resolving or enqueueing event invocations. They are
    # configuration problems, so they are raised, never returned as a
    # {Servus::Error}.
    module Errors
      # Base class for every event invocation error.
      class Error < StandardError; end

      # Raised when an invocation cannot be enqueued because ActiveJob is not
      # loaded. Only +enqueue+ declarations need a job backend.
      class AsyncBackendMissingError < Error
        # @param service [Class] the service that could not be enqueued
        # @return [AsyncBackendMissingError]
        def self.for(service)
          new(
            "Cannot enqueue #{service} from an event: ActiveJob is not loaded. " \
            'Event invocation is always asynchronous and runs through ActiveJob. ' \
            'Require active_job, or remove the enqueue declaration.'
          )
        end
      end

      # Raised when a service has no name. ActiveJob resolves a job by its class
      # name, so a +Class.new(Servus::Base)+ must be assigned to a constant
      # before it can be enqueued.
      class AnonymousServiceError < Error
        # @param service [Class] the anonymous service
        # @return [AnonymousServiceError]
        def self.for(service)
          new(
            "Cannot generate a job class for #{service.inspect}: it is anonymous. " \
            'ActiveJob resolves jobs by class name, so a service must be assigned ' \
            'to a constant before it can be enqueued.'
          )
        end
      end

      # An event payload that is not plain JSON data. Payloads are handed to
      # jobs and subscribers, so they hold only strings, numbers, booleans,
      # nil, arrays and hashes: an id, not a record.
      class InvalidPayloadError < Error
        # @param event_name [Symbol]
        # @param path [String] where the value sits in the payload
        # @param value [Object]
        # @return [InvalidPayloadError]
        def self.for(event_name, path, value)
          new("Event :#{event_name} payload must be plain JSON data; #{path} is " \
              "#{value.class}: #{value.inspect[0, 80]}. Emit an id or a string in its place.")
        end
      end
    end
  end
end
