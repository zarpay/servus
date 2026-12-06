# frozen_string_literal: true

require_relative 'controller/handlers'
require_relative 'controller/dispatch'
require_relative 'controller/streaming'

module Servus
  # Calls services from Rails controllers. The Railtie includes it in every
  # controller.
  #
  # Servus never renders. The action says what each outcome renders, and a
  # failure it says nothing about raises {Servus::Failure}.
  #
  # @example
  #   def create
  #     call_service Treasury::TransferGold::Service, transfer_params do |on|
  #       on.success { |data| render json: data, status: :created }
  #       on.failure(:insufficient_funds) { |error| render json: { error: error.to_h }, status: :unprocessable_entity }
  #     end
  #   end
  module Controller
    include Streaming

    # Thrown by a handler that rendered, to end the action.
    HALT = :servus_halt

    # Calls a service and handles its response with the block's handlers.
    #
    # @param service_class [Class]
    # @param params [Hash, ActionController::Parameters] the service's arguments
    # @yieldparam on [Servus::Controller::Handlers]
    # @return [Object] the data of a success, or the value of the handler that ran
    # @raise [Servus::Failure] for a failure no handler matches
    def call_service(service_class, params = {}, &)
      handle_response(service_class.call(**params.to_h.symbolize_keys), &)
    end

    # Handles a response the action already has, as {#call_service} does.
    #
    # @param response [Servus::Response]
    # @yieldparam on [Servus::Controller::Handlers]
    # @return [Object] the data of a success, or the value of the handler that ran
    # @raise [Servus::Failure] for a failure no handler matches
    def handle_response(response, &)
      @result = response

      Dispatch.new(self, response, Handlers.new(&)).call
    end

    private

    # Catches {HALT} around the action alone, so +after_action+ callbacks still run.
    def send_action(...)
      catch(HALT) { super }
    end
  end
end
