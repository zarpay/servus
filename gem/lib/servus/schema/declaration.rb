# frozen_string_literal: true

module Servus
  module Schema
    # The +schema+ DSL. A class extends this and calls +declare_schemas+ with
    # the kinds it supports; each kind becomes a keyword of +schema+.
    #
    # {#schema_for} reads a schema: compiled, memoized against
    # {Servus::Schema.generation}, and falling back to the nearest ancestor's.
    module Declaration
      # @return [Array<Symbol>] the schema kinds this class supports
      def schema_types
        @schema_types || superclass.schema_types
      end

      # Declares schemas. A kind that is left out keeps its earlier schema.
      #
      # @param schemas [Hash{Symbol => Hash}] schema kind to JSON Schema
      # @raise [ArgumentError] on an unknown kind or an explicit nil
      #
      # @example
      #   schema arguments: { type: 'object', required: ['user_id'] }
      def schema(**schemas)
        validate_schema_kinds!(schemas.keys)

        schemas.each do |type, value|
          raise ArgumentError, nil_schema_message(type) if value.nil?

          instance_variable_set(:"@raw_#{type}_schema", value.with_indifferent_access)
        end

        @compiled_schemas = nil
      end

      # @param type [Symbol, String] one of {#schema_types}
      # @return [Hash, nil] the compiled schema, or nil when none is declared
      # @raise [ArgumentError] for a kind this class does not declare
      def schema_for(type)
        type = type.to_sym
        unless schema_types.include?(type)
          raise ArgumentError, "unknown schema type #{type.to_s.inspect}. Valid: #{schema_types.join(', ')}."
        end

        compiled_schema(type)
      end

      private

      # Names the schema kinds a base class supports, in its class body.
      #
      # @param types [Array<Symbol>]
      #
      # @example
      #   class Servus::Event
      #     extend Servus::Schema::Declaration
      #     declare_schemas :payload
      #   end
      def declare_schemas(*types)
        @schema_types = types.freeze
      end

      def validate_schema_kinds!(types)
        unknown = types - schema_types
        return if unknown.empty?

        raise ArgumentError,
              "unknown schema #{'kind'.pluralize(unknown.size)} #{unknown.map(&:inspect).join(', ')} " \
              "for #{name}. Valid: #{schema_types.map(&:inspect).join(', ')}."
      end

      def nil_schema_message(type)
        "#{name} declared a nil #{type} schema. Pass a Hash, or omit the keyword entirely — " \
          'an explicit nil is usually a lookup that failed, and accepting it would leave this ' \
          'class silently unvalidated.'
      end

      # The schema as authored, from this class or the nearest ancestor.
      def raw_schema(type)
        klass = self

        while klass.respond_to?(:raw_schema, true)
          declared = klass.instance_variable_get(:"@raw_#{type}_schema")
          return declared if declared

          klass = klass.superclass
        end

        nil
      end

      # The compiled schema, memoized. Registering a fragment moves
      # {Servus::Schema.generation}, which throws the memo away, because a ref in
      # this schema may now point at something different.
      def compiled_schema(type)
        generation = Schema.generation
        if @compiled_schemas.nil? || @compiled_generation != generation
          @compiled_schemas    = {}
          @compiled_generation = generation
        end

        return @compiled_schemas[type] if @compiled_schemas.key?(type)

        compiled = Schema.compile(raw_schema(type), context: "#{name} #{type} schema")

        # Compilation rebuilds hashes as it walks, so the indifferent access
        # applied at declaration does not survive it. Readers are public API;
        # restore it rather than making callers know which keys are strings.
        @compiled_schemas[type] = compiled&.with_indifferent_access
      end
    end
  end
end
