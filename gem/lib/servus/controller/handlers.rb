# frozen_string_literal: true

module Servus
  module Controller
    # The handlers an action declares for a response: the +on+ of a
    # +call_service+ block.
    class Handlers
      # A decline handler and the declines it is for.
      #
      # @api private
      DeclineHandler = Struct.new(:names, :kinds, :block) do
        # A handler with no names and no kinds catches every decline.
        def handles?(reason)
          return true if names.empty? && kinds.empty?
          return true if names.any? { |name| reason.matches?(name) }

          kinds.any? { |kind| reason.matches?(kind: kind) }
        end
      end

      # @api private
      # @return [Proc, nil] the handler for a completion
      attr_reader :complete_block

      # @yieldparam on [Handlers]
      def initialize
        @decline_handlers = []

        yield self if block_given?
      end

      # Declares what a completion does.
      #
      # @yieldparam data [Object] the response's data
      # @return [void]
      def complete(&block)
        @complete_block = block
      end

      # Declares what a decline does. Handlers are tried in the order they are
      # written and the first match wins.
      #
      # @param names [Array<Symbol>] full codes or groups
      # @param kind [Symbol, Array<Symbol>, nil] kinds; with no names and no kind, it matches every decline
      # @yieldparam reason [Servus::Reason]
      # @return [void]
      # @raise [Servus::Codes::UnknownCodeError] for a name that is neither a code nor a group
      # @raise [ArgumentError] for an unknown kind
      #
      # @example
      #   on.decline(:"payments.card.declined") { |reason| ... } # a code
      #   on.decline(:"payments.card")          { |reason| ... } # a group
      #   on.decline(kind: :not_found)          { |reason| ... } # a kind
      #   on.decline                            { |reason| ... } # any decline
      def decline(*names, kind: nil, &block)
        names = names.map { |name| Codes.verify_name!(name) }
        kinds = Array(kind).map { |each_kind| Codes.verify_kind!(each_kind) }

        @decline_handlers << DeclineHandler.new(names, kinds, block)
      end

      # @api private
      # @param reason [Servus::Reason]
      # @return [Proc, nil] the first handler declared for the reason
      def decline_block_for(reason)
        handler = @decline_handlers.find { |candidate| candidate.handles?(reason) }
        return nil unless handler

        handler.block
      end
    end
  end
end
