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
      # Why a ref that does not start with +#/+ is refused.
      REMOTE_REF = 'Servus resolves refs against registered schema fragments, which always take the form ' \
                   '"#/<key>" or "#/<key>/<path>". Remote and file refs are not supported.'

      # Why a bare +#/+ is refused.
      NO_KEY = 'it names no schema fragment key.'

      # Why a ref like +#/$defs/x+ is refused: it is written for the enclosing document.
      LOCAL_REF = 'it looks like a local ref. Refs resolve against registered fragments, not against the ' \
                  'enclosing document. Register the shared definition as a fragment and reference it as ' \
                  '"#/<key>/...".'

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

          reason = unsupported_because(value)
          raise InvalidRefError, "#{value.inspect} is not a supported $ref — #{reason}" if reason

          new(value)
        end

        private

        # Why Servus cannot resolve +value+, or nil when it can.
        def unsupported_because(value)
          return REMOTE_REF unless value.start_with?('#/')
          return NO_KEY if value == '#/'
          return LOCAL_REF if value.delete_prefix('#/').start_with?('$')

          nil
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
