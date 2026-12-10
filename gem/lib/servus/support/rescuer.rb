# frozen_string_literal: true

module Servus
  module Support
    # Turns exceptions a service declares with +rescue_from+ into responses,
    # so +call+ needs no begin/rescue blocks.
    module Rescuer
      # Servus's own exceptions are never rescued: +error!+ must reach the
      # caller, and a broken schema is a bug, not a failure.
      NEVER_RESCUED = [
        Servus::Failure,
        Servus::ValidationError
      ].freeze

      class << self
        # @api private
        def included(base)
          base.class_attribute :rescuable_configs, default: []
          base.extend(ClassMethods)
        end

        # The response +service_class+ declared for +exception+.
        #
        # As in Rails, the last declaration that covers the exception wins,
        # so a subclass's declaration comes before its parent's.
        #
        # @param service_class [Class]
        # @param exception [StandardError]
        # @return [Servus::Response, nil] nil when nothing was declared for it,
        #   or its block returned neither a success nor a failure
        # @api private
        def response_for(service_class, exception)
          return if NEVER_RESCUED.any? { |servus_class| exception.is_a?(servus_class) }

          declaration = service_class.rescuable_configs.reverse.find { |candidate| candidate.covers?(exception) }
          return unless declaration

          response = BlockContext.new(exception).respond(declaration)
          response if response.is_a?(Response)
        end
      end

      # One +rescue_from+ declaration: the exceptions it covers, and either
      # the code they fail with, or the block that decides.
      #
      # @api private
      Declaration = Struct.new(:exceptions, :use, :handler) do
        def covers?(exception)
          exceptions.any? { |exception_class| exception.is_a?(exception_class) }
        end
      end

      # What a +rescue_from+ block runs in: +success+ and +failure+ work as
      # they do in the service, and a failure keeps the exception as its cause.
      #
      # @api private
      class BlockContext
        include Outcomes

        # @param exception [StandardError] the exception being rescued
        def initialize(exception)
          @exception = exception
        end

        # @param declaration [Declaration]
        # @return [Object] what its block returned or ended with, or the failure its +use:+ names
        def respond(declaration)
          return failure_response(declaration.use) unless declaration.handler

          # The block either returns a value, or ends early by throwing a
          # failure (+failure+ or a guard's +enforce!+). The flag tells which.
          block_returned = false

          result = catch(:service_failure) do
            value = instance_exec(@exception, &declaration.handler)

            block_returned = true
            value
          end
          return result if block_returned

          with_cause(result)
        end

        private

        # A failure the block ended with. One from +failure+ already has the
        # exception as its cause. One from a guard's +enforce!+ was built
        # without it, so it gets it here.
        def with_cause(response)
          return response unless response.error && response.error.cause.nil?

          Response.new(error: response.error.with_cause(@exception))
        end

        # Every failure the block makes keeps the exception as its cause.
        def failure_attributes
          { cause: @exception }
        end
      end

      # The +rescue_from+ DSL.
      module ClassMethods
        # Declares exceptions that become a response instead of propagating.
        #
        # Without a block, the exception becomes a failure with the code
        # +use+ names, and is kept as the error's +cause+. With a block, the
        # block receives the exception and returns a +success+ or calls
        # +failure+.
        #
        # @param errors [Array<Class>] the exception classes to rescue
        # @param use [Symbol, nil] the full code of a catalog entry; required without a block
        # @yieldparam exception [StandardError]
        # @return [void]
        # @raise [ArgumentError] when given neither +use:+ nor a block
        #
        # A +use:+ code missing from the catalog raises
        # {Servus::Errors::UnknownCodeError} when an exception is rescued with it.
        #
        # @example
        #   rescue_from Net::OpenTimeout, Timeout::Error, use: :"ledger.unavailable"
        #
        #   rescue_from ActiveRecord::RecordInvalid do |exception|
        #     failure(:"records.invalid", data: { errors: exception.record.errors.to_hash })
        #   end
        def rescue_from(*errors, use: nil, &block)
          raise ArgumentError, 'rescue_from needs use: with a code, or a block' unless use || block

          self.rescuable_configs += [Declaration.new(errors, use, block)]
        end
      end
    end
  end
end
