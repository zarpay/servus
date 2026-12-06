# frozen_string_literal: true

module Servus
  module Controller
    # The handlers an action declares for a response: the +on+ of a
    # +call_service+ block.
    class Handlers
      # A failure handler and the failures it is for.
      #
      # @api private
      FailureHandler = Struct.new(:names, :block) do
        def handles?(error)
          names.empty? || names.any? { |name| error.matches?(name) }
        end
      end

      # @return [Proc, nil] the handler for a success
      attr_reader :success_block

      # @yieldparam on [Handlers]
      def initialize
        @failure_handlers = []

        yield self if block_given?
      end

      # Declares what a success does.
      #
      # @yieldparam data [Object] the response's data
      # @return [void]
      def success(&block)
        @success_block = block
      end

      # Declares what a failure does. Handlers are tried in the order they are
      # written and the first match wins.
      #
      # @param names [Array<Symbol>] codes, groups or kinds; none matches every failure
      # @yieldparam error [Servus::Error]
      # @return [void]
      def failure(*names, &block)
        @failure_handlers << FailureHandler.new(names, block)
      end

      # @param error [Servus::Error]
      # @return [Proc, nil] the first handler declared for the error
      def failure_block_for(error)
        @failure_handlers.find { |handler| handler.handles?(error) }&.block
      end
    end
  end
end
