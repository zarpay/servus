# frozen_string_literal: true

module Servus
  module Testing
    # Builds responses for specs that stub a service.
    #
    # @example
    #   RSpec.configure { |config| config.include Servus::Testing::ResponseBuilders }
    #
    #   allow(TransferService).to receive(:call).and_return(servus_completed_response(transferred: 50))
    module ResponseBuilders
      # @param data [Object, nil]
      # @return [Servus::Response] a completion with the data
      #
      # @example
      #   servus_completed_response(transferred: 50)
      def servus_completed_response(data = {})
        Servus::Response.new(data: data)
      end

      # A declined response, with the reason a service's +decline+ would build.
      #
      # @param code [Symbol] the full code of a catalog entry
      # @param message [String, nil]
      # @param data [Object, nil]
      # @return [Servus::Response]
      # @raise [Servus::Codes::UnknownCodeError] for a code that is not in the catalog
      #
      # @example
      #   servus_declined_response(:"treasury.insufficient_funds", data: { available: 10 })
      def servus_declined_response(code, message: nil, data: nil)
        Servus::Response.new(reason: Servus::Codes.build(code, message:, data:))
      end
    end
  end
end
