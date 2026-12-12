# frozen_string_literal: true

module Servus
  # What every service call returns: a completion carrying data, or a decline
  # carrying a reason.
  #
  # @example
  #   result = Treasury::TransferGold::Service.call(**params)
  #   result.completed? ? result.data : result.reason.message
  class Response
    # @return [Object, nil] what the service produced; a Hash is wrapped in a
    #   {Servus::Support::DataObject}. Always nil on a decline: a decline's
    #   detail is on +reason.data+.
    attr_reader :data

    # @return [Servus::Reason, nil] nil when the service completed
    attr_reader :reason

    # @param data [Object, nil]
    # @param reason [Servus::Reason, nil]
    def initialize(data: nil, reason: nil)
      @data   = Support::DataObject.wrap(data)
      @reason = reason
    end

    # @return [Boolean]
    def completed?
      reason.nil?
    end

    # @return [Boolean]
    def declined?
      !completed?
    end
  end
end
