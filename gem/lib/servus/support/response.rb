# frozen_string_literal: true

module Servus
  module Support
    # What every service call returns: a success carrying data, or a failure
    # carrying an error and, optionally, data.
    #
    # @example
    #   result = Treasury::TransferGold::Service.call(**params)
    #   result.success? ? result.data : result.error.message
    class Response
      # @return [Object, nil] the service's data; a Hash is wrapped in a {DataObject}
      attr_reader :data

      # @return [Servus::Support::Errors::ServiceError, nil] nil on success
      attr_reader :error

      # @param data [Object, nil]
      # @return [Response]
      def self.success(data = nil)
        new(true, data, nil)
      end

      # @param error [Servus::Support::Errors::ServiceError]
      # @param data [Object, nil]
      # @return [Response]
      def self.failure(error, data = nil)
        new(false, data, error)
      end

      # Prefer {.success} and {.failure}.
      #
      # @param success [Boolean]
      # @param data [Object, nil]
      # @param error [Servus::Support::Errors::ServiceError, nil]
      def initialize(success, data, error)
        @success = success
        @data = DataObject.wrap(data)
        @error = error
      end

      # @return [Boolean]
      def success?
        @success
      end

      # @return [Boolean]
      def failure?
        !@success
      end
    end
  end
end
