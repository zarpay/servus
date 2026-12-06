# frozen_string_literal: true

module Servus
  module Support
    # The two ways a service says how it ended. Every response Servus builds
    # on a service's behalf comes from these methods.
    module Outcomes
      # A successful response.
      #
      # @param data [Object, nil] what the service produced, usually a Hash
      # @return [Servus::Support::Response]
      #
      # @example
      #   success(transfer_id: transfer.id)
      def success(data = nil)
        Response.success(data)
      end

      # A failed response. It ends the service only when +call+ returns it;
      # see {Servus::Base#failure!} to end the service from anywhere.
      #
      # @param message [String, nil] defaults to the error type's own message
      # @param data [Object, nil] structured detail, checked against the +failure+ schema
      # @param type [Class] a {Servus::Support::Errors::ServiceError} subclass
      # @return [Servus::Support::Response]
      #
      # @example
      #   return failure('Account not found', type: NotFoundError) unless account
      def failure(message = nil, data: nil, type: Errors::ServiceError)
        Response.failure(type.new(message), data)
      end
    end
  end
end
