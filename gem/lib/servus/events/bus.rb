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

        # Subscribes to every Servus event emission.
        #
        # @yield [event_name, payload, started_at:, finished_at:, id:]
        # @yieldparam event_name [Symbol]
        # @yieldparam payload [Hash]
        # @yieldparam started_at [Time]
        # @yieldparam finished_at [Time]
        # @yieldparam id [String] the notification id
        # @return [Object] the subscription, for unsubscribing
        #
        # @example
        #   Servus::Events::Bus.subscribe_all do |event_name, payload, started_at:, **|
        #     ForwardEventJob.perform_later(event: event_name.to_s, payload: payload.as_json)
        #   end
        def subscribe_all(&block)
          ActiveSupport::Notifications.subscribe(/^servus\.events\./) do |name, started, finished, id, payload|
            event_name = name.delete_prefix('servus.events.').to_sym
            block.call(event_name, payload, started_at: started, finished_at: finished, id: id)
          end
        end

        # Logs every event emission. Called once at boot by the Railtie.
        #
        # @return [void]
        def enable_logging!
          return if @logging_enabled

          subscribe_all do |event_name, payload, **meta|
            duration_ms = (meta[:finished_at] - meta[:started_at]) * 1000
            Servus::Support::Logger.log_event(event_name, payload, event_id: meta[:id], duration_ms:)
          end

          @logging_enabled = true
        end

        # Forgets every registered event. For tests and development reloading.
        #
        # @return [void]
        def clear
          @events = nil
        end

        private

        # Collects invocations from every router, drops duplicates by key (the
        # first wins) and enqueues the rest, inside an
        # ActiveSupport::Notifications event. Private: an event is emitted
        # through its Event class or a service's +emits+, which enrich and
        # validate the payload first.
        #
        # @param event_name [Symbol] the event to emit
        # @param payload [Hash] the event payload
        # @return [void]
        def emit(event_name, payload)
          ActiveSupport::Notifications.instrument('emit.servus', { event: event_name, payload: }) do
            ActiveSupport::Notifications.instrument(notification_name(event_name), payload) do
              resolve_invocations(event_name, payload)
                .uniq(&:key)
                .each(&:enqueue)
            end
          end
        end

        def resolve_invocations(event_name, payload)
          Servus.config.routers.flat_map { |router| router.resolve(event_name, payload) }
        end

        # @return [Hash{Symbol => Class}] event name to Event class
        def events
          @events ||= {}
        end

        def notification_name(event_name)
          "servus.events.#{event_name}"
        end
      end
    end
  end
end
