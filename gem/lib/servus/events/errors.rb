# frozen_string_literal: true

module Servus
  module Events
    # Errors raised while resolving or enqueueing event invocations. They are
    # configuration problems, so they are raised, never returned as a
    # {Servus::Reason}.
    module Errors
      # Base class for every event invocation error.
      class Error < StandardError; end

      # Raised when the arguments for an enqueued service are not a Hash. A
      # decline's default payload is the response's {Servus::Reason}, so an
      # +enqueue+ for such an event needs a block that builds the arguments.
      class InvalidArgumentsError < Error
        class << self
          # @param event_class [Class] the Event class that declares the enqueue
          # @param service [Class] the service that could not be enqueued
          # @param arguments [Object] what was to be passed as its arguments
          # @return [InvalidArgumentsError]
          def for(event_class, service, arguments)
            new(
              "Cannot enqueue #{service} from #{event_class}: its arguments are a " \
              "#{arguments.class}, not a Hash. Give enqueue a block that returns the " \
              "service's arguments, such as: enqueue(#{service}) { |payload| { code: payload.code } }"
            )
          end
        end
      end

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
    end
  end
end
