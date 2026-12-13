# frozen_string_literal: true

module Servus
  module Support
    # Writes Servus's log lines from its notifications: +call.servus+,
    # +stream.servus+ and +emit.servus+. Lines about a service go through that
    # service's {Servus::Base.logger}; event lines through {Logger.logger}.
    #
    # It writes nothing while +config.logging+ is false, for an application
    # that logs or traces from the notifications itself.
    #
    # @api private
    class LogSubscriber
      # The keys of an +emit.servus+ notification that are not the event's
      # payload: what Servus adds, and what ActiveSupport adds when a handler
      # raises.
      NOT_EVENT_PAYLOAD = %i[metadata exception exception_object].freeze

      class << self
        # Subscribes to Servus's notifications. Safe to call more than once:
        # only the first call subscribes.
        #
        # @return [void]
        def attach!
          return if @attached

          subscriber = new

          # +call.servus+ is wrapped around the call, so the subscriber gets
          # both +start+ and +finish+.
          ActiveSupport::Notifications.subscribe('call.servus', subscriber)

          ActiveSupport::Notifications.subscribe('stream.servus') do |*, payload|
            subscriber.stream(payload)
          end

          ActiveSupport::Notifications.subscribe('emit.servus') do |event|
            subscriber.emit(event.payload, event.duration)
          end

          @attached = true
        end
      end

      # Logs that a service is being called, and with what.
      #
      # @param payload [Hash] the +call.servus+ payload
      # @return [void]
      def start(_name, _id, payload)
        return unless logging?

        service = payload[:service]
        args    = payload[:args].inspect
        service.logger.info("Calling #{service.name} with args: #{args}")
      end

      # Logs how a service call ended: completed, declined, or an exception.
      #
      # @param payload [Hash] the +call.servus+ payload
      # @return [void]
      def finish(_name, _id, payload)
        return unless logging?

        if payload[:exception_object]
          log_exception(payload[:service], payload[:exception_object])
        elsif payload[:response]
          log_outcome(payload)
        end

        # With neither, the call was left by a +throw+ from outside Servus
        # (as Warden's is): there is no outcome to report.
      end

      # Logs how many values a stream sent, and its reason if it declined.
      #
      # @param payload [Hash] the +stream.servus+ payload
      # @return [void]
      def stream(payload)
        return unless logging?

        # The stream adds +written+ as it ends. Without it, the reader's own
        # block raised: that exception is the reader's to report, and it is
        # the notification's +exception_object+.
        return unless payload.key?(:written)

        service = payload[:service]
        written = payload[:written]
        reason  = payload[:reason]

        if reason
          service.logger.warn("#{service.name} stream declined after #{written} values with reason: #{reason}")
        else
          service.logger.info("#{service.name} streamed #{written} values")
        end
      end

      # Logs an emitted event, with how long its handlers took.
      #
      # @param payload [Hash] the +emit.servus+ payload
      # @param duration_ms [Float]
      # @return [void]
      def emit(payload, duration_ms)
        return unless logging?

        metadata      = payload[:metadata]
        took          = "#{duration_ms.round(1)}ms"
        event_payload = payload.except(*NOT_EVENT_PAYLOAD).inspect

        Logger.logger.info("[#{metadata.id}] Event :#{metadata.name} (#{took}) #{event_payload}")
      end

      private

      def logging?
        Servus.config.logging
      end

      def log_outcome(payload)
        service = payload[:service]
        took    = "#{payload[:duration_ms].round(1)}ms#{database_note(payload)}"

        if payload[:outcome] == :complete
          service.logger.info("#{service.name} completed in #{took}")
        else
          reason = payload[:response].reason
          service.logger.warn("#{service.name} declined in #{took} with reason: #{reason}#{cause_note(reason)}")
        end
      end

      # " (5 queries, 1.8ms db)", when the call ran queries ActiveRecord
      # counted; otherwise an empty string.
      # The exception a +rescue_from+ turned into the decline, which the
      # reason's own words no longer carry.
      def cause_note(reason)
        cause = reason.cause
        cause ? " (caused by #{cause.class}: #{cause.message})" : ''
      end

      def database_note(payload)
        count = payload[:db_queries]
        return '' if count.nil? || count.zero?

        queries = count == 1 ? '1 query' : "#{count} queries"
        runtime = "#{payload[:db_runtime_ms].round(1)}ms db"
        " (#{queries}, #{runtime})"
      end

      def log_exception(service, exception)
        if exception.is_a?(Servus::ValidationError)
          service.logger.error("#{service.name} validation error: #{exception.message}")
        else
          service.logger.error("#{service.name} uncaught exception: #{exception.class} - #{exception.message}")
        end
      end
    end
  end
end
