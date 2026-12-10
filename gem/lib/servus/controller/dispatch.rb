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
      def initialize(controller, response, handlers)
        @controller = controller
        @response   = response
        @handlers   = handlers
      end

      # @return [Object] the data of a success, or the value of the handler that ran
      # @raise [Servus::Failure] for a failure no handler matches
      def call
        if @response.success?
          handle_success
        else
          handle_failure
        end
      end

      private

      # A success without a handler is left to the action, which gets the data.
      def handle_success
        handler = @handlers.success_block
        return @response.data unless handler

        finish handler.call(@response.data)
      end

      # A failure without a handler raises. So does one whose handler has no
      # +respond_to+ branch for the request's format.
      def handle_failure
        handler = @handlers.failure_block_for(@response.error)
        raise Failure.for(@response) unless handler

        finish handler.call(@response.error)
      rescue ActionController::UnknownFormat
        raise Failure.for(@response)
      end

      # A handler that rendered ends the action. One that did not gives its value back.
      def finish(value)
        throw HALT if @controller.performed?

        value
      end
    end
  end
end
