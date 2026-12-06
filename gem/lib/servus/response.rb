# frozen_string_literal: true

module Servus
  # What every service call returns: a success carrying data, or a failure
  # carrying an error.
  #
  # @example
  #   result = Treasury::TransferGold::Service.call(**params)
  #   result.success? ? result.data : result.error.message
  class Response
    # @return [Object, nil] what the service produced; a Hash is wrapped in a
    #   {Servus::Support::DataObject}. Always nil on failure: a failure's
    #   detail is on +error.data+.
    attr_reader :data

    # @return [Servus::Error, nil] nil on success
    attr_reader :error

    # @param data [Object, nil]
    # @param error [Servus::Error, nil]
    def initialize(data: nil, error: nil)
      @data = Support::DataObject.wrap(data)
      @error = error
    end

    # @return [Boolean]
    def success?
      error.nil?
    end

    # @return [Boolean]
    def failure?
      !success?
    end

    # Runs the next step of a chain, unless a step before it failed.
    #
    # @yieldparam data [Object] this response's data
    # @return [Servus::Response] the block's response, or this failure
    #
    # @example
    #   Treasury::ReserveFunds::Service.call(**params)
    #     .then { |reserve| Ravens::DispatchReceipt::Service.call(transfer_id: reserve.transfer_id) }
    def then
      success? ? yield(data) : self
    end
  end
end
