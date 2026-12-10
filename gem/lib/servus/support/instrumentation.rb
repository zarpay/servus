# frozen_string_literal: true

module Servus
  module Support
    # Publishes Servus's notifications.
    #
    # +call.servus+, for every service call, carries:
    #
    # - +service+: the service class
    # - +args+: the arguments, records shown by class and id, filtered
    # - +call_id+, +parent_call_id+: this call, and the call it was made in
    # - +correlation_id+: shared by every call and event in the chain
    # - +outcome+: +:success+, +:failure+ or +:exception+
    # - +response+: the {Servus::Response}, unless it raised
    # - +code+, +kind+: the failure's, for a failure
    # - +duration_ms+: how long the call took
    #
    # +stream.servus+ carries +service+, +written+ and +error+.
    #
    # @api private
    module Instrumentation
      # Runs a service call in its own place in the context, and publishes it.
      #
      # @param service_class [Class]
      # @param args [Hash]
      # @yieldreturn [Servus::Response]
      # @return [Servus::Response]
      def self.instrument_call(service_class, args, &)
        parent = Context.current
        call_id = Context.new_id
        correlation_id = parent.correlation_id || Context.new_id
        payload = { service: service_class, args: Logger.log_parameters(args),
                    call_id:, parent_call_id: parent.call_id, correlation_id:, outcome: :exception }

        Context.with(call_id:, correlation_id:) { publish_call(payload, &) }
      end

      def self.publish_call(payload)
        started = now
        ActiveSupport::Notifications.instrument('call.servus', payload) do
          response = yield
          payload.merge!(response:, outcome: response.success? ? :success : :failure,
                         code: response.error&.code, kind: response.error&.kind)
          response
        ensure
          payload[:duration_ms] = ((now - started) * 1000).round(3)
        end
      end

      def self.instrument_stream(service_class, &)
        payload = { service: service_class }
        ActiveSupport::Notifications.instrument('stream.servus', payload, &)
      end

      def self.now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      private_class_method :publish_call, :now
    end
  end
end
