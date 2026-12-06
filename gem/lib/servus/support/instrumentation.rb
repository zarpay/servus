# frozen_string_literal: true

module Servus
  module Support
    # Sends the +call.servus+ notification around a service call. Does no work
    # unless something subscribes to it.
    #
    # @api private
    module Instrumentation
      # @param service_class [Class]
      # @param args [Hash] the call's arguments; they are filtered before being reported
      # @yieldreturn [Servus::Response]
      # @return [Servus::Response] what the block returned
      def self.instrument_call(service_class, args)
        return yield unless ActiveSupport::Notifications.notifier.listening?('call.servus')

        # The outcome stays :exception unless the block returns a response.
        payload = { service: service_class, args: Logger.log_parameters(args), outcome: :exception }
        ActiveSupport::Notifications.instrument('call.servus', payload) do
          payload[:response] = yield
          payload[:outcome] = outcome_for(payload[:response])
          payload[:response]
        end
      end

      # Wraps the reading of a stream in a +stream.servus+ notification.
      #
      # @param service_class [Class]
      # @yieldparam payload [Hash] the block adds +:written+ and +:error+
      # @return [Object] the block's value
      def self.instrument_stream(service_class, &)
        payload = { service: service_class }

        ActiveSupport::Notifications.instrument('stream.servus', payload, &)
      end

      # @param response [Servus::Response]
      # @return [Symbol] :success, :failure or :guard
      def self.outcome_for(response)
        return :success if response.success?

        response.error.guard? ? :guard : :failure
      end
    end
  end
end
