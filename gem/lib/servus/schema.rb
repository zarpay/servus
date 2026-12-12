# frozen_string_literal: true

require 'did_you_mean'

module Servus
  # Registry of reusable JSON Schema fragments. A service or event points at
  # a fragment with a +$ref+ of the form +#/<key>/<path>+.
  #
  # An unregistered key raises {UnknownKeyError} rather than returning nil, so
  # a declared contract is never skipped silently.
  #
  # @example
  #   Servus::Schema.register('core', { '$defs' => { 'amount' => { 'type' => 'integer' } } })
  #
  #   schema arguments: {
  #     type: 'object',
  #     properties: { gold_dragons: { '$ref' => '#/core/$defs/amount' } }
  #   }
  module Schema
    @registry = {}.freeze
    @cache    = Cache.new
    @mutex    = Mutex.new

    class << self
      # @return [Servus::Schema::Cache] memoized ref resolutions
      attr_reader :cache

      # Counter that moves whenever the registry changes. Compiled schemas are
      # memoized against it and rebuilt when it moves.
      #
      # @return [Integer]
      def generation
        cache.generation
      end

      # Registers a fragment under +key+. Registering an equal value again does
      # nothing; a different value replaces it and bumps {generation}.
      #
      # @param key [String, Symbol] referenced as +#/<key>/...+
      # @param fragment [Hash]
      # @return [ActiveSupport::HashWithIndifferentAccess] the normalized fragment
      # @raise [InvalidKeyError] if the key is blank or contains a +/+
      # @raise [ArgumentError] if the fragment is not a Hash
      def register(key, fragment)
        key        = normalize_key(key)
        normalized = normalize_fragment(key, fragment)

        cache.invalidate! if store(key, normalized)

        normalized
      end

      # A registered fragment, or the definition at +path+ within it, as authored
      # with its +$ref+s intact.
      #
      # @param key [String, Symbol]
      # @param path [Array<String, Symbol>] literal keys to walk within the fragment
      # @return [ActiveSupport::HashWithIndifferentAccess, Object] frozen
      # @raise [UnknownKeyError] if nothing is registered under +key+
      # @raise [RefNotFoundError] if the path is not in the fragment
      #
      # @example
      #   Servus::Schema.fetch('core', '$defs', 'amount')
      def fetch(key, *path)
        key      = key.to_s
        fragment = @registry.fetch(key) do
          raise UnknownKeyError.for(key, available: @registry.keys)
        end
        segments = path.map(&:to_s)

        Path.walk(fragment, key, segments)
      end

      # As {fetch}, with every +$ref+ resolved. Memoized.
      #
      # @param key [String, Symbol]
      # @param path [Array<String, Symbol>]
      # @return [Hash, Object]
      # @raise [UnknownKeyError] if nothing is registered under +key+
      # @raise [RefNotFoundError] if the path is not in the fragment
      # @raise [Error] if a ref within it cannot be resolved
      def resolve(key, *path)
        ref     = "#/#{[key, *path].join('/')}"
        pointer = { '$ref' => ref }

        compile(pointer, context: "schema #{ref}")
      end

      # @return [Hash{String => Hash}] every registered fragment, refs resolved
      # @raise [Error] if a ref cannot be resolved
      def compile_all
        compiled = {}

        keys.each do |key|
          compiled[key] = compile(fetch(key), context: "schema fragment #{key.inspect}")
        end

        compiled
      end

      # @return [Array<String>] registered keys, sorted
      def keys
        @registry.keys.sort
      end

      # Compiles a schema, replacing every +$ref+ with the fragment it names.
      #
      # @param schema [Hash, nil]
      # @param context [String, nil] names the schema in error messages
      # @return [Hash, nil] nil if +schema+ was nil
      # @raise [Error] if a ref cannot be resolved
      def compile(schema, context: nil)
        return nil if schema.nil?

        Compiler.new(context: context).compile(schema)
      end

      # Clears the registry. For test suites.
      def reset!
        restore({}.freeze)
      end

      # @return [Hash] the registry state, for {restore}
      def snapshot
        @registry
      end

      # Restores a {snapshot}.
      def restore(snapshot)
        @mutex.synchronize { @registry = snapshot }
        cache.invalidate!
      end

      private

      # Swaps in a new frozen registry rather than editing the old one, so a
      # reader that already holds the old one is never disturbed.
      #
      # @return [Boolean] whether the registry changed
      def store(key, normalized)
        @mutex.synchronize do
          existing = @registry[key]
          return false if existing == normalized

          Support::Logger.log_schema_override(key) if existing
          @registry = @registry.merge(key => normalized).freeze
          true
        end
      end

      def normalize_key(key)
        key = key.to_s

        raise InvalidKeyError, 'schema fragment key cannot be blank' if key.strip.empty?

        if key.include?('/')
          raise InvalidKeyError,
                "schema fragment key #{key.inspect} cannot contain '/' — " \
                'it is the separator in $ref paths, so the key would be unreferenceable'
        end

        key
      end

      # A frozen copy, so later changes to the caller's Hash cannot reach the registry.
      def normalize_fragment(key, fragment)
        unless fragment.is_a?(Hash)
          raise ArgumentError, "schema fragment for #{key.inspect} must be a Hash, got #{fragment.class}"
        end

        copy = fragment.deep_dup.with_indifferent_access
        deep_freeze(copy)
      end

      def deep_freeze(value)
        case value
        when Hash
          value.each_value { |item| deep_freeze(item) }
        when Array
          value.each { |item| deep_freeze(item) }
        end

        value.freeze
      end
    end
  end
end
