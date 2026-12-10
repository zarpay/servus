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
      class << self
        # Subscribes once.
        #
        # @return [void]
        def attach!
          return if @attached

          subscriber = new
          ActiveSupport::Notifications.subscribe('call.servus', subscriber)
          ActiveSupport::Notifications.subscribe('stream.servus') { |*, payload| subscriber.stream(payload) }
          ActiveSupport::Notifications.subscribe('emit.servus') { |event| subscriber.emit(event.payload, event.duration) }
          @attached = true
        end
      end

      # @param payload [Hash] the +call.servus+ payload
      def start(_name, _id, payload)
        return unless logging?

        service = payload[:service]
        service.logger.info("Calling #{service.name} with args: #{payload[:args].inspect}")
      end

      # @param payload [Hash] the +call.servus+ payload
      def finish(_name, _id, payload)
        return unless logging?

        if payload[:exception_object]
          log_exception(payload[:service], payload[:exception_object])
        else
          log_outcome(payload)
        end
      end

      # @param payload [Hash] the +stream.servus+ payload
      def stream(payload)
        return unless logging? && payload.key?(:written)

        service = payload[:service]
        if payload[:error]
          service.logger.warn(
            "#{service.name} stream failed after #{payload[:written]} values " \
            "with error: #{payload[:error]}"
          )
        else
          service.logger.info("#{service.name} streamed #{payload[:written]} values")
        end
      end

      # @param payload [Hash] the +emit.servus+ payload
      def emit(payload, duration_ms)
        return unless logging?

        metadata = payload[:metadata]
        took     = "#{duration_ms.round(1)}ms"
        Logger.logger.info("[#{metadata.id}] Event :#{metadata.name} (#{took}) #{payload[:payload].inspect}")
      end

      private

      def logging?
        Servus.config.logging
      end

      def log_outcome(payload)
        service = payload[:service]
        took    = "#{payload[:duration_ms].round(1)}ms#{database_note(payload)}"
        if payload[:outcome] == :success
          service.logger.info("#{service.name} succeeded in #{took}")
        else
          service.logger.warn("#{service.name} failed in #{took} with error: #{payload[:response].error}")
        end
      end

      # " (5 queries, 1.8ms db)", when the call ran queries ActiveRecord counted.
      def database_note(payload)
        return '' unless payload[:db_queries]&.positive?

        queries = payload[:db_queries] == 1 ? '1 query' : "#{payload[:db_queries]} queries"
        " (#{queries}, #{payload[:db_runtime_ms].round(1)}ms db)"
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
