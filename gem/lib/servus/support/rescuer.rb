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
      # @return [Servus::Support::Response, nil] nil when nothing was declared
      #   for it, or its block chose neither +success+ nor +failure+
      # @api private
      def self.response_for(service_class, exception)
        config = service_class.rescuable_configs.find do |candidate|
          candidate[:errors].any? { |error_class| exception.is_a?(error_class) }
        end
        return unless config
        return BlockContext.new.evaluate(exception, &config[:handler]) if config[:handler]

        Response.failure(config[:error_type].new("[#{exception.class}]: #{exception.message}"))
      end

      # What a +rescue_from+ block runs in. The block ends by calling
      # +success+ or +failure+, and the last one called is the response.
      #
      # @api private
      class BlockContext
        include Outcomes

        # @return [Servus::Support::Response, nil]
        def evaluate(exception, &)
          instance_exec(exception, &)
          @response
        end

        def success(...)
          @response = super
        end

        def failure(...)
          @response = super
        end
      end

      # The +rescue_from+ DSL.
      module ClassMethods
        # Declares exceptions that become a response instead of propagating.
        #
        # Without a block, the exception becomes a failure of type +use+ whose
        # message names the original exception. With a block, the block
        # receives the exception and decides, by calling +success+ or +failure+.
        #
        # @param errors [Array<Class>] the exception classes to rescue
        # @param use [Class] the {Servus::Support::Errors::ServiceError} subclass to fail with
        # @yieldparam exception [StandardError]
        # @return [void]
        #
        # @example
        #   rescue_from Net::OpenTimeout, Timeout::Error, use: ServiceUnavailableError
        #
        #   rescue_from ActiveRecord::RecordInvalid do |exception|
        #     failure("Invalid: #{exception.message}", type: ValidationError)
        #   end
        def rescue_from(*errors, use: Servus::Support::Errors::ServiceError, &block)
          self.rescuable_configs = rescuable_configs + [{ errors: errors, error_type: use, handler: block }]
        end
      end
    end
  end
end
