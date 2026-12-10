# frozen_string_literal: true

module Servus
  module Schema
    # A parsed +$ref+ to a registered fragment. Two forms are supported:
    #
    #   #/core                  # the whole fragment registered as "core"
    #   #/core/$defs/amount     # a path within it
    #
    # Segments are literal hash keys, not JSON Pointer tokens, and +$defs+ has
    # no special meaning.
    class Ref
      # Ref forms Servus does not support, each with the reason. The first
      # match raises {InvalidRefError}.
      REJECTIONS = [
        [
          ->(value) { !value.start_with?('#/') },
          'Servus resolves refs against registered schema fragments, which always take the form ' \
          '"#/<key>" or "#/<key>/<path>". Remote and file refs are not supported.'
        ],
        [
          ->(value) { value == '#/' },
          'it names no schema fragment key.'
        ],
        [
          ->(value) { value.delete_prefix('#/').start_with?('$') },
          'it looks like a local ref. Refs resolve against registered fragments, not against the ' \
          'enclosing document. Register the shared definition as a fragment and reference it as ' \
          '"#/<key>/...".'
        ]
      ].freeze

      # @return [String] the ref as written
      attr_reader :value

      # @return [String] the registry key the ref names
      attr_reader :key

      # @return [Array<String>] the path within the fragment, empty for a whole fragment
      attr_reader :segments

      class << self
        # @param value [Object] the raw +$ref+ value
        # @return [Ref]
        # @raise [InvalidRefError] if the value is not a supported form
        #
        # @example
        #   Servus::Schema::Ref.parse('#/core/$defs/amount').key # => "core"
        def parse(value)
          unless value.is_a?(String)
            raise InvalidRefError,
                  "$ref must be a String, got #{value.class}: #{value.inspect}"
          end

          _, explanation = REJECTIONS.find { |rejects, _| rejects.call(value) }

          raise InvalidRefError, "#{value.inspect} is not a supported $ref — #{explanation}" if explanation

          new(value)
        end
      end

      # @param value [String] a ref already known to be well formed
      def initialize(value)
        @value           = value
        @key, *@segments = value.delete_prefix('#/').split('/')
      end
    end
  end
end
