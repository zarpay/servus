# frozen_string_literal: true

require_relative 'controller/handlers'
require_relative 'controller/dispatch'
require_relative 'controller/streaming'

module Servus
  # Calls services from Rails controllers. The Railtie includes it in every
  # controller.
  #
  # Servus never renders. The action says what each outcome renders, and a
  # decline it says nothing about raises {Servus::Error}.
  #
  # @example
  #   def create
  #     call_service Treasury::TransferGold::Service, transfer_params do |on|
  #       on.complete { |data| render json: data, status: :created }
  #       on.decline(:"treasury.insufficient_funds") do |reason|
  #         render json: { reason: reason.to_h }, status: :unprocessable_entity
  #       end
  #     end
  #   end
  module Controller
    include Streaming

    # Thrown by a handler that rendered, to end the action.
    HALT = :servus_halt

    # Calls a service and handles its response with the block's handlers.
    # The whole response is kept in +@result+, for views and for anything
    # later in the action.
    #
    # @param service_class [Class]
    # @param params [Hash, ActionController::Parameters] the service's arguments
    # @yieldparam on [Servus::Controller::Handlers]
    # @return [Object] the data of a completion, or the value of the handler that ran
    # @raise [Servus::Error] for a decline no handler matches
    def call_service(service_class, params = {}, &)
      # The handlers are built first, so a code they misname raises before
      # the service runs and writes anything.
      handlers = Handlers.new(&)
      @result  = service_class.call(**params.to_h.symbolize_keys)

      Dispatch.new(self, @result, handlers, halts: @servus_in_action).call
    end

    private

    # Runs the action alone, after the +before_action+ callbacks: in the
    # configured default context, and catching {HALT} so +after_action+
    # callbacks still run.
    #
    # A handler that renders throws {HALT} only here, where it is caught. In a
    # callback a render already stops the chain, as in any Rails callback, so
    # +call_service+ returns there and nothing is thrown.
    def send_action(...)
      @servus_in_action = true

      catch(HALT) do
        Servus::Context.with_default(self, correlation_id: request.request_id) do
          super
        end
      end
    ensure
      @servus_in_action = false
    end
  end
end
