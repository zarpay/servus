# frozen_string_literal: true

module Servus
  # A decline raised instead of returned: by {Servus::Base#error!} in a
  # service, and by +call_service+ in a controller that does not handle it.
  #
  # Every kind has its own subclass, such as +Servus::Error::NotFound+, so an
  # error can be rescued, and given an HTTP status, by its kind.
  #
  # @example
  #   rescue_from Servus::Error do |error|
  #     render json: { reason: error.reason.to_h }, status: error.status
  #   end
  class Error < StandardError
    # @return [Servus::Response] the declined response
    attr_reader :response

    class << self
      # @param response [Servus::Response] a declined response
      # @return [Servus::Error] an instance of the subclass for the reason's kind
      def for(response)
        class_for(response.reason.kind).new(response)
      end

      # @param kind [Symbol]
      # @return [Class] the subclass for the kind, defined the first time it is asked for
      def class_for(kind)
        name = kind.to_s.camelize
        return const_get(name, false) if const_defined?(name, false)

        const_set(name, Class.new(Error))
      end

      # @return [Hash{String => Integer}] the HTTP status of each kind's subclass, by class name
      def statuses
        Codes.catalog.kinds.to_h.transform_keys { |kind| class_for(kind).name }
      end
    end

    # @param response [Servus::Response]
    def initialize(response)
      @response = response
      super(response.reason.to_s)
    end

    # @return [Servus::Reason]
    def reason
      response.reason
    end

    # @return [Integer] the HTTP status of the reason's kind
    def status
      Codes.catalog.kinds.status(reason.kind)
    end
  end
end
