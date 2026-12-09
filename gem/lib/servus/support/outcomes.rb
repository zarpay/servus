# frozen_string_literal: true

module Servus
  module Support
    # How a service says how it ended: it returns {#success}, or calls
    # {#failure}, which ends it from wherever it is called.
    module Outcomes
      # A successful response, for +call+ to return.
      #
      # @param data [Object, nil] what the service produced, usually a Hash
      # @return [Servus::Response]
      #
      # @example
      #   success(transfer_id: transfer.id)
      def success(data = nil)
        Response.new(data: data)
      end

      # Ends the service with a failed response, from anywhere +call+ reaches:
      # +call+ itself, a method it calls, a +stream+ block or a +rescue_from+
      # block. Nothing after it runs.
      #
      # It is a +throw+, not an exception: +rescue+ does not see it and
      # +ensure+ still runs.
      #
      # @param code [Symbol] the full code of a catalog entry
      # @param message [String, nil] overrides the catalog's message
      # @param data [Object, nil] structured detail, checked against the entry's +data+ schema
      # @return [void] never returns
      # @raise [Servus::Errors::UnknownCodeError] for a code that is not in the catalog
      #
      # @example
      #   failure(:"treasury.insufficient_funds", data: { available: balance }) if balance < amount
      #
      # @note Leaving an ActiveRecord +transaction+ or +with_lock+ block this way
      #   commits it, as any non-exception exit does.
      def failure(code, message: nil, data: nil)
        throw :service_failure, failure_response(code, message:, data:)
      end

      private

      # The failed response {#failure} ends the service with.
      def failure_response(code, **)
        Response.new(error: Errors.build(code, **failure_attributes, **))
      end

      # What every failure built here carries besides its code, message and data.
      def failure_attributes
        {}
      end
    end
  end
end
