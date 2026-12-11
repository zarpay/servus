# frozen_string_literal: true

module Servus
  module Support
    # How a service says how it ended: it returns {#complete}, or calls
    # {#decline}, which ends it from wherever it is called.
    module Outcomes
      # A completed response, for +call+ to return.
      #
      # @param data [Object, nil] what the service produced, usually a Hash
      # @return [Servus::Response]
      #
      # @example
      #   complete(transfer_id: transfer.id)
      def complete(data = nil)
        Response.new(data: data)
      end

      # Ends the service with a declined response, from anywhere +call+
      # reaches: +call+ itself, a method it calls, a +stream+ block or a
      # +rescue_from+ block. Nothing after it runs.
      #
      # It is a +throw+, not an exception: +rescue+ does not see it and
      # +ensure+ still runs.
      #
      # @param code [Symbol] the full code of a catalog entry
      # @param message [String, nil] overrides the catalog's message
      # @param data [Object, nil] structured detail, checked against the entry's +data+ schema
      # @return [void] never returns
      # @raise [Servus::Codes::UnknownCodeError] for a code that is not in the catalog
      #
      # @example
      #   decline(:"treasury.insufficient_funds", data: { available: balance }) if balance < amount
      #
      # @note Leaving an ActiveRecord +transaction+ or +with_lock+ block this way
      #   commits it, as any non-exception exit does.
      def decline(code, message: nil, data: nil)
        throw :service_declined, declined_response(code, message:, data:)
      end

      private

      # The declined response {#decline} ends the service with.
      def declined_response(code, **)
        Response.new(reason: Codes.build(code, **reason_attributes, **))
      end

      # What every reason built here carries besides its code, message and data.
      def reason_attributes
        {}
      end
    end
  end
end
