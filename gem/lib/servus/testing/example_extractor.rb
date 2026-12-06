# frozen_string_literal: true

module Servus
  module Testing
    # Collects the example values a JSON Schema carries: +example+ (one value)
    # or +examples+ (a list, one picked at random), through nested objects and
    # arrays.
    #
    # @example
    #   ExampleExtractor.extract(ProcessPayment::Service, :arguments)
    #   # => { user_id: 123, amount: 100.0 }
    class ExampleExtractor
      # @param service_class [Class]
      # @param schema_type [Symbol] +:arguments+, +:result+ or +:failure+
      # @return [Hash{Symbol => Object}] empty when the class has no such schema
      def self.extract(service_class, schema_type)
        schema = load_schema(service_class, schema_type)
        return {} unless schema

        new(schema).extract
      end

      # @param schema [Hash, nil] a JSON Schema
      def initialize(schema)
        @schema = deep_symbolize_keys(schema)
      end

      # @return [Hash{Symbol => Object}] the example of each property that has one
      def extract
        return {} unless @schema.is_a?(Hash)

        extract_examples_from_properties(@schema)
      end

      private

      def extract_examples_from_properties(schema)
        properties = schema[:properties]
        return {} unless properties

        properties.each_with_object({}) do |(key, property_schema), examples|
          example_value = extract_example_value(property_schema)
          examples[key.to_sym] = example_value unless example_value.nil? && !explicit_nil_example?(property_schema)
        end
      end

      def extract_example_value(property_schema)
        return nil unless property_schema.is_a?(Hash)

        return get_example_from_keyword(property_schema) if example_keyword?(property_schema)

        return extract_examples_from_properties(property_schema) if nested_object?(property_schema)

        return extract_array_example(property_schema) if array_type?(property_schema)

        nil
      end

      def example_keyword?(property_schema)
        property_schema.key?(:example) || property_schema.key?(:examples)
      end

      # Tells "no example" from "the example is nil".
      def explicit_nil_example?(property_schema)
        property_schema.key?(:example) && property_schema[:example].nil?
      end

      def get_example_from_keyword(property_schema)
        return property_schema[:example] if property_schema.key?(:example)

        examples = property_schema[:examples]
        return nil unless examples.is_a?(Array) && examples.any?

        examples.sample
      end

      def nested_object?(property_schema)
        property_schema[:type] == 'object' && property_schema[:properties]
      end

      def array_type?(property_schema)
        property_schema[:type] == 'array'
      end

      # The array's own example, or else one item built from the items schema.
      def extract_array_example(property_schema)
        return get_example_from_keyword(property_schema) if example_keyword?(property_schema)

        items_schema = property_schema[:items]
        return nil unless items_schema

        if nested_object?(items_schema)
          item_example = extract_examples_from_properties(items_schema)
          return [item_example] if item_example.any?
        elsif example_keyword?(items_schema)
          return [get_example_from_keyword(items_schema)]
        end

        nil
      end

      def deep_symbolize_keys(value)
        case value
        when Hash
          value.each_with_object({}) do |(key, val), result|
            result[key.to_sym] = deep_symbolize_keys(val)
          end
        when Array
          value.map { |item| deep_symbolize_keys(item) }
        else
          value
        end
      end

      # The compiled schema, so examples inside +$ref+'d fragments are found.
      def self.load_schema(service_class, schema_type)
        service_class.schema_for(schema_type)
      end

      private_class_method :load_schema
    end
  end
end
