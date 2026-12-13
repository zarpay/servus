# frozen_string_literal: true

module Servus
  module Controller
    # Runs the handler an action declared for a response.
    #
    # @api private
    class Dispatch
      # @param controller [ActionController::Metal]
      # @param response [Servus::Response]
      # @param handlers [Handlers]
      # @param halts [Boolean] whether a handler that rendered ends the action:
      #   true inside an action, false in a callback, where the render does
      def initialize(controller, response, handlers, halts: true)
        @controller = controller
        @response   = response
        @handlers   = handlers
        @halts      = halts
      end

      # @return [Object] the data of a completion, or the value of the handler that ran
      # @raise [Servus::Error] for a decline no handler matches
      def call
        if @response.completed?
          handle_completed
        else
          handle_declined
        end
      end

      private

      # A completion without a handler is left to the action, which gets the data.
      def handle_completed
        handler = @handlers.complete_block
        return @response.data unless handler

        finish handler.call(@response.data)
      end

      # A decline without a handler raises. So does one whose handler has no
      # +respond_to+ branch for the request's format.
      def handle_declined
        handler = @handlers.decline_block_for(@response.reason)
        raise Error.for(@response) unless handler

        finish handler.call(@response.reason)
      rescue ActionController::UnknownFormat
        raise Error.for(@response)
      end

      # A handler that rendered ends the action. One that did not gives its value back.
      def finish(value)
        throw HALT if @halts && @controller.performed?

        value
      end
    end
  end
end
