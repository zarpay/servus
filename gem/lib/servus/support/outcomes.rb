# frozen_string_literal: true

module Servus
  module Support
    # The two ways a service says how it ended. Every response Servus builds
    # on a service's behalf comes from these methods.
    module Outcomes
      # A successful response.
      #
      # @param data [Object, nil] what the service produced, usually a Hash
      # @return [Servus::Response]
      #
      # @example
      #   success(transfer_id: transfer.id)
      def success(data = nil)
        Response.success(data)
      end

      # A failed response. It ends the service only when +call+ returns it;
      # see {Servus::Base#failure!} to end the service from anywhere.
      #
      # The failure is named by a code from the error catalog. A short code
      # is looked up from the service's namespace outwards. Where the catalog
      # is not strict, a failure may name a kind instead.
      #
      # @param code [Symbol, nil] a catalog code
      # @param kind [Symbol, nil] the kind, for a failure with no code
      # @param message [String, nil] overrides the catalog's message
      # @param data [Object, nil] structured detail, checked against the entry's +data+ schema
      # @return [Servus::Response]
      # @raise [Servus::Errors::UnknownCodeError] for a code that is in no catalog file
      #
      # @example
      #   return failure(:insufficient_funds, data: { available: balance })
      #   return failure(kind: :conflict, message: 'Account is closed')
      def failure(code = nil, kind: nil, message: nil, data: nil)
        Response.failure(Errors.build(code, kind:, message:, data:, from: failure_namespace))
      end

      private

      # The class short codes are looked up from.
      def failure_namespace
        self.class
      end
    end
  end
end
