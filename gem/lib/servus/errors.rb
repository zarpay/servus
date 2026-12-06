# frozen_string_literal: true

module Servus
  # The error catalog: the codes a team has declared, and how a failure is
  # turned into a {Servus::Error} from one.
  #
  # @see Servus::Errors::Catalog
  module Errors
    # A catalog file is malformed, or two files disagree.
    class InvalidCatalogError < StandardError; end

    # A failure named a code that is in no catalog file.
    class UnknownCodeError < StandardError; end

    # A failure named no catalogued code while +config.error_catalog+ is +:strict+.
    class UncataloguedError < StandardError; end

    # The catalog of errors Servus itself fails with.
    BUILT_IN = File.expand_path('errors/built_in.yml', __dir__)

    class << self
      # The catalog in use, read from +config.errors_path+ the first time it is needed.
      #
      # @return [Servus::Errors::Catalog]
      def catalog
        @catalog ||= load_catalog
      end

      # Replaces the catalog, mainly for tests.
      #
      # @param catalog [Servus::Errors::Catalog, nil] nil has it read again from disk
      attr_writer :catalog

      # Reads the catalog from disk again and logs its warnings.
      #
      # @return [Servus::Errors::Catalog]
      # @raise [InvalidCatalogError]
      def reload!
        @catalog = load_catalog
        @catalog.warnings.each { |warning| Servus.logger.warn("Servus error catalog: #{warning}") }
        @catalog
      end

      # Builds the error for a failure.
      #
      # @param name [Symbol, nil] a catalog code, or a kind where the catalog is not strict
      # @param kind [Symbol, nil] the kind of a failure that names no code
      # @param message [String, nil] overrides the catalog's message
      # @param data [Object, nil]
      # @param from [Class, nil] the class a short code is looked up from
      # @param options [Hash] passed to {Servus::Error#initialize}: +cause+, +guard+
      # @return [Servus::Error]
      # @raise [ArgumentError] for a failure that names neither a code nor a kind, or both
      # @raise [UnknownCodeError] for a code that is in no catalog file
      # @raise [UncataloguedError] for a failure without a code when the catalog is strict
      # rubocop:disable-next Metrics/ParameterLists
      def build(name = nil, kind: nil, message: nil, data: nil, from: nil, **)
        refuse_ambiguous!(name, kind)

        entry = name && catalog.resolve(name, namespace: namespace_of(from))
        return Error.new(code: entry.code, kind: entry.kind, entry:, message:, data:, **) if entry

        kind ||= kind_named(name)
        refuse_uncatalogued!(kind)
        Error.new(code: kind, kind:, message:, data:, **)
      end

      # The dotted path short codes are looked up from, for a class: its
      # enclosing modules. +Treasury::Transfers::Create::Service+ gives
      # +"treasury.transfers.create"+.
      #
      # @param klass [Class, nil]
      # @return [String, nil]
      def namespace_of(klass)
        return unless klass&.name

        klass.name.split('::')[0...-1].map(&:underscore).join('.')
      end

      # The catalog files +config.errors_path+ matches, relative paths being
      # taken from +config.root+.
      #
      # @return [Array<String>]
      # @raise [InvalidCatalogError] when a path other than the default matches no file
      def files
        pattern = Servus.config.errors_path
        files = Dir.glob(File.expand_path(pattern, Servus.config.root))
        return files if files.any? || pattern == Servus::Config::DEFAULT_ERRORS_PATH

        raise InvalidCatalogError, "config.errors_path #{pattern.inspect} matches no file"
      end

      private

      def load_catalog
        Catalog.load(files)
      end

      def refuse_ambiguous!(name, kind)
        unless name.nil? || name.is_a?(Symbol)
          raise ArgumentError,
                "a failure is named by a code, as a Symbol; got #{name.inspect}. " \
                'Pass the text as message:, for example failure(:not_found, message: "Account not found").'
        end
        raise ArgumentError, 'a failure needs a code, or a kind: when it has none' if name.nil? && kind.nil?
        raise ArgumentError, "pass either the code #{name.inspect} or kind:, not both" if name && kind
      end

      # A name that is not a code may be a kind, which is how a failure is
      # written before it has a catalog entry.
      def kind_named(name)
        return name if catalog.kinds.known?(name)

        suggestions = catalog.suggestions(name)
        hint = suggestions.empty? ? '' : " Did you mean #{suggestions.map(&:inspect).join(', ')}?"
        raise UnknownCodeError, "#{name.inspect} is not a code in the error catalog, nor a kind.#{hint}"
      end

      def refuse_uncatalogued!(kind)
        unless catalog.kinds.known?(kind)
          raise ArgumentError, "unknown kind #{kind.inspect}. Known: #{catalog.kinds.names.join(', ')}"
        end
        return unless Servus.config.error_catalog == :strict

        raise UncataloguedError,
              "a failure of kind #{kind.inspect} names no catalogued code, and config.error_catalog is :strict"
      end
    end
  end
end
