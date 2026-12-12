# frozen_string_literal: true

module Servus
  module Schema
    # Base class of every schema registry and compilation error. These are
    # bugs in a schema: raised, never returned as a {Servus::Reason}.
    class Error < StandardError; end

    # Raised when a +$ref+ names a fragment key that is not registered.
    class UnknownKeyError < Error
      class << self
        # @param key [String] the key that was not found
        # @param available [Array<String>] the registered keys
        # @return [UnknownKeyError] with the nearest key suggested
        def for(key, available:)
          return new(nothing_registered(key)) if available.empty?

          new("unknown schema key #{key.inspect}.#{suggestion(key, available)}")
        end

        private

        def nothing_registered(key)
          "unknown schema key #{key.inspect}: no schema fragments are registered. " \
            'Register one with Servus::Schema.register(key, fragment).'
        end

        def suggestion(key, available)
          matches = DidYouMean::SpellChecker.new(dictionary: available).correct(key)
          return '' if matches.empty?

          " Did you mean: #{matches.map(&:inspect).join(', ')}?"
        end
      end
    end

    # Raised when a +$ref+ names a registered key but the path within it is absent.
    class RefNotFoundError < Error; end

    # Raised when a +$ref+ value is not a supported ref form.
    class InvalidRefError < Error; end

    # Raised when a key passed to {Servus::Schema.register} cannot be referenced.
    class InvalidKeyError < Error; end

    # Raised when refs form a cycle.
    class CircularReferenceError < Error; end

    # Raised when a schema nests more deeply than
    # {Servus::Schema::Compiler::MAX_DEPTH}. A deep schema is not a cycle.
    class DepthExceededError < Error; end
  end
end
