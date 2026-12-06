# frozen_string_literal: true

require_relative 'example_extractor'

module Servus
  module Testing
    # Test helpers that build arguments and responses from the examples in a
    # service's schemas.
    #
    # @example
    #   RSpec.configure { |config| config.include Servus::Testing::ExampleBuilders }
    #
    #   args = servus_arguments_example(ProcessPayment::Service, amount: 50.0)
    #   expect(ProcessPayment::Service.call(**args)).to be_service_success
    module ExampleBuilders
      # The examples in a service's arguments schema, ready to pass to +.call+.
      #
      # @param service_class [Class]
      # @param overrides [Hash] values to merge over the schema's examples
      # @return [Hash{Symbol => Object}] empty when there is no arguments schema
      def servus_arguments_example(service_class, overrides = {})
        extract_example_from(service_class, :arguments, overrides)
      end

      # A success response whose data is the example in the service's result schema.
      #
      # @param service_class [Class]
      # @param overrides [Hash] values to merge over the schema's examples
      # @return [Servus::Response]
      def servus_result_example(service_class, overrides = {})
        example = extract_example_from(service_class, :result, overrides)
        Servus::Response.new(data: example)
      end

      # A failure response whose error data is the example in the service's
      # +failure+ schema.
      #
      # @param service_class [Class]
      # @param overrides [Hash] values to merge over the schema's examples
      # @param code [Symbol, nil] a catalog code; defaults to the kind +:unprocessable+
      # @return [Servus::Response]
      #
      # @example
      #   servus_failure_example(ProcessPayment::Service, reason: 'expired_card', code: :'card.expired')
      #
      # @note To override a field that is itself named +code+, pass the overrides as a hash:
      #   +servus_failure_example(Service, { code: 'x' })+
      def servus_failure_example(service_class, overrides = {}, code: :unprocessable, **keyword_overrides)
        example = extract_example_from(service_class, :failure, overrides.merge(keyword_overrides))

        servus_failure_response(code, data: example, from: service_class)
      end

      # @param data [Hash]
      # @return [Servus::Response] a success wrapping the data
      #
      # @example
      #   allow(TransferService).to receive(:call).and_return(servus_success_response(transferred: 50))
      def servus_success_response(data = {})
        Servus::Response.new(data: data)
      end

      # A failure response, built as {Servus::Base#failure} builds one.
      #
      # @param code [Symbol, nil] a catalog code, or a kind
      # @param kind [Symbol, nil] the kind, for a failure with no code
      # @param message [String, nil]
      # @param data [Hash, nil]
      # @param from [Class, nil] the class a short code is looked up from
      # @return [Servus::Response]
      #
      # @example
      #   allow(TransferService).to receive(:call).and_return(
      #     servus_failure_response(:'treasury.insufficient_funds', data: { available: 10 })
      #   )
      def servus_failure_response(code = nil, kind: nil, message: nil, data: nil, from: nil)
        Servus::Response.new(error: Servus::Errors.build(code, kind:, message:, data:, from:))
      end

      private

      def extract_example_from(service_class, schema_type, overrides = {})
        examples = ExampleExtractor.extract(service_class, schema_type)
        examples.deep_merge(overrides.deep_symbolize_keys)
      end
    end
  end
end
