# frozen_string_literal: true

module Servus
  module Events
    # Abstract base class for event routers. A router decides which services
    # to enqueue when an event fires. Subclass it, implement {#resolve}, and
    # list the instance in +config.routers+.
    #
    # @see Servus::Events::ClassRouter
    class Router
      # Returns the invocations to enqueue for the event. Evaluate any
      # conditions here: the Bus does no further filtering.
      #
      # @param event_name [Symbol] the emitted event
      # @param payload [Hash] the event payload
      # @param metadata [Servus::Events::Metadata, nil] who emitted it, when
      #   and in which chain of calls; the Bus always passes it
      # @return [Array<Servus::Events::Invocation>]
      # @raise [NotImplementedError] on the abstract base class
      def resolve(event_name, payload, metadata = nil)
        raise NotImplementedError, "#{self.class}#resolve must be implemented"
      end
    end
  end
end
