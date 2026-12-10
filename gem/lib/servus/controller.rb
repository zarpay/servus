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
  #       on.failure(:"treasury.insufficient_funds") do |error|
  #         render json: { error: error.to_h }, status: :unprocessable_entity
  #       end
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
      @result = service_class.call(**params.to_h.symbolize_keys)

      Dispatch.new(self, @result, Handlers.new(&)).call
    end

    private

    # Runs the action alone, after the +before_action+ callbacks: in the
    # configured request context, and catching {HALT} so +after_action+
    # callbacks still run.
    def send_action(...)
      catch(HALT) { in_servus_context { super } }
    end

    # Runs the block in the context {Servus::Config#request_context} returns,
    # or as it is when none is configured.
    def in_servus_context(&)
      context = Servus.config.request_context
      return yield unless context

      attributes = instance_exec(&context).to_h.symbolize_keys
      attributes[:correlation_id] ||= request.request_id
      Servus.with_context(**attributes, &)
    end
  end
end
