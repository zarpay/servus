# frozen_string_literal: true

module Servus
  module Controller
    # The handlers an action declares for a response: the +on+ of a
    # +call_service+ block.
    class Handlers
      # A failure handler and the failures it is for.
      #
      # @api private
      FailureHandler = Struct.new(:names, :kinds, :block) do
        # A handler with no names and no kinds catches every failure.
        def handles?(error)
          return true if names.empty? && kinds.empty?
          return true if names.any? { |name| error.matches?(name) }

          kinds.any? { |kind| error.matches?(kind: kind) }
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
      # @param names [Array<Symbol>] full codes or groups
      # @param kind [Symbol, Array<Symbol>, nil] kinds; with no names and no kind, it matches every failure
      # @yieldparam error [Servus::Error]
      # @return [void]
      # @raise [Servus::Errors::UnknownCodeError] for a name that is neither a code nor a group
      # @raise [ArgumentError] for an unknown kind
      #
      # @example
      #   on.failure(:"payments.card.declined") { |error| ... } # a code
      #   on.failure(:"payments.card")          { |error| ... } # a group
      #   on.failure(kind: :not_found)          { |error| ... } # a kind
      #   on.failure                            { |error| ... } # any failure
      def failure(*names, kind: nil, &block)
        names = names.map { |name| Errors.verify_name!(name) }
        kinds = Array(kind).map { |each_kind| Errors.verify_kind!(each_kind) }

        @failure_handlers << FailureHandler.new(names, kinds, block)
      end

      # @param error [Servus::Error]
      # @return [Proc, nil] the first handler declared for the error
      def failure_block_for(error)
        handler = @failure_handlers.find { |candidate| candidate.handles?(error) }
        return nil unless handler

        handler.block
      end
    end
  end
end
