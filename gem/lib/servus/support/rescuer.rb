# frozen_string_literal: true

module Servus
  module Support
    # Turns exceptions a service declares with +rescue_from+ into responses,
    # so +call+ needs no begin/rescue blocks.
    module Rescuer
      # @api private
      def self.included(base)
        base.class_attribute :rescuable_configs, default: []
        base.extend(ClassMethods)
      end

      # The response +service_class+ declared for +exception+.
      #
      # @param service_class [Class]
      # @param exception [StandardError]
      # @return [Servus::Response, nil] nil when nothing was declared for it,
      #   or its block returned neither a success nor a failure
      # @api private
      def self.response_for(service_class, exception)
        config = config_for(service_class, exception)
        return unless config

        response = BlockContext.new(service_class, exception).respond(config)
        response if response.is_a?(Response)
      end

      def self.config_for(service_class, exception)
        service_class.rescuable_configs.find do |config|
          config[:errors].any? { |error_class| exception.is_a?(error_class) }
        end
      end
      private_class_method :config_for

      # What a +rescue_from+ block runs in: +success+ and +failure+ work as
      # they do in the service, and a failure keeps the exception as its cause.
      #
      # @api private
      class BlockContext
        include Outcomes

        def initialize(service_class, exception)
          @service_class = service_class
          @exception = exception
        end

        # @param config [Hash] one +rescue_from+ declaration
        # @return [Object] what the block returned, or the failure +use:+ names
        def respond(config)
          return failure(config[:use]) unless config[:handler]

          instance_exec(@exception, &config[:handler])
        end

        private

        def failure_context
          { from: @service_class, cause: @exception }
        end
      end

      # The +rescue_from+ DSL.
      module ClassMethods
        # Declares exceptions that become a response instead of propagating.
        #
        # Without a block, the exception becomes a failure with the code or
        # kind +use+ names, and is kept as the error's +cause+. With a block,
        # the block receives the exception and returns a +success+ or a
        # +failure+.
        #
        # @param errors [Array<Class>] the exception classes to rescue
        # @param use [Symbol, nil] a catalog code, or a kind; required without a block
        # @yieldparam exception [StandardError]
        # @return [void]
        # @raise [ArgumentError] when given neither +use:+ nor a block
        #
        # @example
        #   rescue_from Net::OpenTimeout, Timeout::Error, use: :unavailable
        #
        #   rescue_from ActiveRecord::RecordInvalid do |exception|
        #     failure(:invalid, data: { errors: exception.record.errors.to_hash })
        #   end
        def rescue_from(*errors, use: nil, &block)
          raise ArgumentError, 'rescue_from needs use: with a code or kind, or a block' unless use || block

          self.rescuable_configs = rescuable_configs + [{ errors: errors, use: use, handler: block }]
        end
      end
    end
  end
end
