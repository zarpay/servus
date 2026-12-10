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

        # Subscribes to every Servus event emission. A subscriber that raises
        # is reported through ActiveSupport's error reporter (+Rails.error+)
        # and does not reach the code that emitted the event.
        #
        # @yield [event_name, payload, metadata]
        # @yieldparam event_name [Symbol]
        # @yieldparam payload [Hash]
        # @yieldparam metadata [Servus::Events::Metadata]
        # @return [Object] the subscription, for unsubscribing
        #
        # @example
        #   Servus::Events::Bus.subscribe_all do |event_name, payload, metadata|
        #     ForwardEventJob.perform_later(event: event_name.to_s, payload:, metadata: metadata.to_h.as_json)
        #   end
        def subscribe_all(&block)
          ActiveSupport::Notifications.subscribe(/^servus\.events\./) do |*, data|
            block.call(data[:metadata].name, data[:payload], data[:metadata])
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
        # The metadata is taken now, in the emitter's context. Inside a
        # database transaction the event goes out once the outermost one
        # commits, and not at all if it rolls back.
        #
        # @param event_name [Symbol] the event to emit
        # @param payload [Hash] the event payload
        # @param service [Class, nil] the service emitting it, if one is
        # @return [void]
        # @raise [Servus::Events::Errors::InvalidPayloadError] for a payload that is not plain JSON data
        def emit(event_name, payload, service: nil)
          payload = payload.__getobj__ if payload.is_a?(Servus::Support::DataObject)
          path, value = Servus::Support::Plain.offense(payload)
          raise Errors::InvalidPayloadError.for(event_name, path, value) if path

          metadata = Metadata.build(event_name, payload, service:)
          context = Context.current
          after_commit { dispatch(payload, metadata, context) }
        end

        # Publishes the event and enqueues what its routers resolve, in the
        # emitter's context with the event as the cause of those jobs.
        def dispatch(payload, metadata, context)
          Context.with(**context.to_h, call_id: nil, causation_id: metadata.id) do
            data = { payload:, metadata: }
            ActiveSupport::Notifications.instrument('emit.servus', data) do
              ActiveSupport::Notifications.instrument(notification_name(metadata.name), data) do
                resolve_invocations(metadata.name, payload).uniq(&:key).each(&:enqueue)
              end
            end
          end
        end

        def after_commit(&)
          return yield unless defined?(ActiveRecord) && ActiveRecord.respond_to?(:after_all_transactions_commit)

          ActiveRecord.after_all_transactions_commit(&)
        end

        # Logs the error, and reports it to Rails' error reporter so an error
        # tracker subscribed there sees it too.
        def report_subscriber_error(error)
          Servus::Support::Logger.logger.error("Servus event subscriber raised #{error.class}: #{error.message}")
          ActiveSupport.error_reporter&.report(error, handled: true, source: 'servus.events')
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
