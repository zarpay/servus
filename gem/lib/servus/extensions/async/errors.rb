# frozen_string_literal: true

module Servus
  module Extensions
    module Async
      # Errors raised by asynchronous execution.
      module Errors
        # Base class for every async error.
        class AsyncError < StandardError; end

        # Raised when enqueueing a job fails, usually because the job backend is
        # unreachable or misconfigured.
        class JobEnqueueError < AsyncError; end

        # Raised by +call_async+ when the service's generated job has no name
        # because the application already owns the constant. No worker could
        # deserialize such a job.
        class JobNameConflictError < AsyncError
          class << self
            # @param service [Class] the service whose job constant is taken
            # @param const_name [String] the constant the application owns
            # @return [JobNameConflictError]
            def for(service, const_name)
              new(
                "Cannot enqueue #{service.name}: its generated job was not published because " \
                "#{const_name} is already defined by the application. An unnamed job would " \
                'enqueue but no worker could deserialize it. Rename the service or the ' \
                "application's #{const_name} to stop the collision."
              )
            end
          end
        end
      end
    end
  end
end
