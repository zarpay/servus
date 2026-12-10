# frozen_string_literal: true

module Servus
  # A failure raised instead of returned: by {Servus::Base#error!} in a
  # service, and by +call_service+ in a controller that does not handle it.
  #
  # Every kind has its own subclass, such as +Servus::Failure::NotFound+, so a
  # failure can be rescued, and given an HTTP status, by its kind.
  #
  # @example
  #   rescue_from Servus::Failure do |failure|
  #     render json: { error: failure.error.to_h }, status: failure.status
  #   end
  class Failure < StandardError
    # @return [Servus::Response] the failed response
    attr_reader :response

    class << self
      # @param response [Servus::Response] a failed response
      # @return [Servus::Failure] an instance of the subclass for the error's kind
      def for(response)
        class_for(response.error.kind).new(response)
      end

      # @param kind [Symbol]
      # @return [Class] the subclass for the kind, defined the first time it is asked for
      def class_for(kind)
        name = kind.to_s.camelize
        return const_get(name, false) if const_defined?(name, false)

        const_set(name, Class.new(Failure))
      end

      # @return [Hash{String => Integer}] the HTTP status of each kind's subclass, by class name
      def statuses
        Errors.catalog.kinds.to_h.transform_keys { |kind| class_for(kind).name }
      end
    end

    # @param response [Servus::Response]
    def initialize(response)
      @response = response
      super(response.error.to_s)
    end

    # @return [Servus::Error]
    def error
      response.error
    end

    # @return [Integer] the HTTP status of the error's kind
    def status
      Errors.catalog.kinds.status(error.kind)
    end
  end
end
