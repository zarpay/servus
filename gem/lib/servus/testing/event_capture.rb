# frozen_string_literal: true

module Servus
  module Testing
    # Captures the events a block emits, for the RSpec matchers and the
    # Minitest assertions alike.
    module EventCapture
      # One emitted event.
      #
      # @!attribute [r] name
      #   @return [Symbol]
      # @!attribute [r] payload
      #   @return [Hash] the event payload, as its notification carries it
      # @!attribute [r] metadata
      #   @return [Servus::Events::Metadata]
      Event = Data.define(:name, :payload, :metadata)

      extend self

      # Runs the block and returns the events it emitted, in order. Every
      # emitted event publishes a +servus.events.<name>+ notification.
      #
      # @yield the code under test
      # @return [Array<Event>]
      def capture
        events = []

        subscription = ActiveSupport::Notifications.subscribe(/^servus\.events\./) do |*, data|
          metadata = data[:metadata]
          events << Event.new(
            name: metadata.name,
            payload: data.except(:metadata),
            metadata: metadata
          )
        end

        yield
        events
      ensure
        ActiveSupport::Notifications.unsubscribe(subscription) if subscription
      end

      # @param event [Symbol, Class] an event name or an Event class
      # @return [Symbol] the event's name
      def name_of(event)
        if event.is_a?(Symbol)
          event
        else
          event.event_name
        end
      end
    end
  end
end
