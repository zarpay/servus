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
      #   or its block chose neither +success+ nor +failure+
      # @api private
      def self.response_for(service_class, exception)
        config = service_class.rescuable_configs.find do |candidate|
          candidate[:errors].any? { |error_class| exception.is_a?(error_class) }
        end
        return unless config
        return BlockContext.new(service_class).evaluate(exception, &config[:handler]) if config[:handler]

        Response.failure(Errors.build(config[:use], from: service_class, cause: exception))
      end

      # What a +rescue_from+ block runs in. The block ends by calling
      # +success+ or +failure+, and the last one called is the response.
      #
      # @api private
      class BlockContext
        include Outcomes

        def initialize(service_class)
          @service_class = service_class
        end

        # @return [Servus::Response, nil]
        def evaluate(exception, &)
          @exception = exception
          instance_exec(exception, &)
          @response
        end

        def success(...)
          @response = super
        end

        def failure(code = nil, **)
          @response = Response.failure(Errors.build(code, from: @service_class, cause: @exception, **))
        end

        private

        # Short codes resolve as they do inside the service itself.
        def failure_namespace
          @service_class
        end
      end

      # The +rescue_from+ DSL.
      module ClassMethods
        # Declares exceptions that become a response instead of propagating.
        #
        # Without a block, the exception becomes a failure with the code or
        # kind +use+ names, and is kept as the error's +cause+. With a block,
        # the block receives the exception and decides, by calling +success+
        # or +failure+.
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
