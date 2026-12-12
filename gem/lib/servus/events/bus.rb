# frozen_string_literal: true

module Servus
  module Events
    # Maps event names to Event classes and dispatches emitted events through
    # the configured routers.
    class Bus
      class << self
        # Registers the Event class for an event name. A name has one class.
        #
        # @param name [Symbol] the event name
        # @param event_class [Class] the Event subclass
        # @return [void]
        # @raise [RuntimeError] if the name is already registered
        def register_event(name, event_class)
          return if events[name].equal?(event_class)

          if events.key?(name)
            raise "Event :#{name} is already registered to #{events[name]}. Cannot register #{event_class}"
          end

          events[name] = event_class
        end

        # @param name [Symbol] the event name
        # @return [Class, nil] the Event class registered for it
        def event_for(name)
          events[name]
        end

        # Every registered Event class, once each, in the order they were
        # registered.
        #
        # @return [Array<Class>]
        def registered_events
          events.values.uniq
        end

        # Subscribes to every event. A subscriber that raises is logged and
        # reported to +Rails.error+, and does not reach the code that emitted
        # the event.
        #
        # @yieldparam event_name [Symbol]
        # @yieldparam payload [Hash] the payload's keys; a Reason arrives as its +to_h+
        # @yieldparam metadata [Servus::Events::Metadata]
        # @return [Object] the subscription, for unsubscribing
        #
        # @example
        #   Servus::Events::Bus.subscribe_all do |event_name, payload, metadata|
        #     AuditLog.record(event_name, payload, actor: metadata.actor)
        #   end
        def subscribe_all(&block)
          ActiveSupport::Notifications.subscribe(/^servus\.events\./) do |*, data|
            block.call(data[:metadata].name, data.except(:metadata), data[:metadata])
          rescue StandardError => e
            report_subscriber_error(e)
          end
        end

        # Forgets every registered event. For tests and development reloading.
        #
        # @return [void]
        def clear
          @events = nil
        end

        private

        # Emits an event whose payload its Event class or a service's +emits+
        # has validated. Private: those are the ways to emit.
        #
        # The notifications carry the payload's own keys at the top level,
        # plus +:metadata+. A subscriber reads +event.payload[:transferred]+
        # and +event.payload[:metadata]+.
        #
        # @param event_name [Symbol]
        # @param payload [Hash, Servus::Reason] a Reason is published as its +to_h+
        # @param service [Class, nil] the service emitting it, if one is
        # @return [void]
        # @raise [ArgumentError] for a payload with its own +metadata+ key
        def emit(event_name, payload, service: nil)
          notification = notification_for(event_name, payload)
          metadata     = Metadata.build(event_name, service:)

          notification[:metadata] = metadata

          ActiveSupport::Notifications.instrument('emit.servus', notification) do
            ActiveSupport::Notifications.instrument("servus.events.#{event_name}", notification) do
              enqueue_reactions(metadata, payload)
            end
          end
        end

        # The payload as a Hash, refusing the one key Servus adds to it.
        def notification_for(event_name, payload)
          fields = payload.to_h

          if fields.key?(:metadata) || fields.key?('metadata')
            raise ArgumentError,
                  "The payload of :#{event_name} has a metadata key. Servus adds metadata " \
                  'to every event notification, so a payload may not use that name.'
          end

          fields.dup
        end

        # Enqueues the jobs the routers resolve for the event, each once,
        # with the event as their cause.
        def enqueue_reactions(metadata, payload)
          invocations = Servus.config.routers.flat_map do |router|
            router.resolve(metadata.name, payload, metadata)
          end
          unique_invocations = invocations.uniq(&:key)

          # The event's own correlation id goes with it, so an event emitted
          # outside any context still links its reactions back to it.
          Context.within(causation_id: metadata.id, correlation_id: metadata.correlation_id) do
            unique_invocations.each(&:enqueue)
          end
        end

        def report_subscriber_error(error)
          message = "Servus event subscriber raised #{error.class}: #{error.message}"
          Servus::Support::Logger.logger.error(message)

          ActiveSupport.error_reporter&.report(error, handled: true, source: 'servus.events')
        end

        # @return [Hash{Symbol => Class}] event name to Event class
        def events
          @events ||= {}
        end
      end
    end
  end
end
