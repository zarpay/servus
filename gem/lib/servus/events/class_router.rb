# frozen_string_literal: true

module Servus
  module Events
    # The default router. It reads the +enqueue+ declarations of the Event
    # class registered for the event.
    #
    # @see Servus::Events::Router
    class ClassRouter < Router
      # @param event_name [Symbol] the emitted event
      # @param payload [Hash] the event payload
      # @return [Array<Servus::Events::Invocation>] the invocations to enqueue
      def resolve(event_name, payload)
        event_class = Bus.event_for(event_name)
        return [] unless event_class

        event_class.invocations_for(payload)
      end
    end
  end
end
