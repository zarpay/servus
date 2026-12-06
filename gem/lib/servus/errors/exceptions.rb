# frozen_string_literal: true

module Servus
  module Errors
    # A failure named something that is neither a catalog code nor a kind.
    class UnknownCodeError < StandardError
      MESSAGE = '%<name>s is not a code in the error catalog, nor a kind.'
      HINT = ' Did you mean %<suggestions>s?'

      # @param name [Object] what the failure named
      # @param suggestions [Array<Symbol>] codes it may have been meant to be
      def initialize(name, suggestions = [])
        message = format(MESSAGE, name: name.inspect)
        message += format(HINT, suggestions: suggestions.map(&:inspect).join(', ')) if suggestions.any?
        super(message)
      end
    end

    # A failure named only a kind while +config.error_catalog+ is +:strict+.
    class UncataloguedError < StandardError
      MESSAGE = 'a failure of kind %<kind>s names no catalogued code, and config.error_catalog is :strict'

      # @param kind [Symbol]
      def initialize(kind)
        super(format(MESSAGE, kind: kind.inspect))
      end
    end

    # A catalog file cannot be used as written.
    class InvalidCatalogError < StandardError; end

    # Two catalog entries have the same code.
    class DuplicateCodeError < InvalidCatalogError
      MESSAGE = '%<code>s is declared in both %<first>s and %<second>s'

      # @param first [Entry]
      # @param second [Entry]
      def initialize(first, second)
        super(format(MESSAGE, code: first.code, first: first.source, second: second.source))
      end
    end

    # A catalog entry has a kind that no file defines.
    class UnknownKindError < InvalidCatalogError
      MESSAGE = '%<source>s: %<code>s has unknown kind %<kind>s. Known: %<known>s'

      # @param entry [Entry]
      # @param kinds [Kinds]
      def initialize(entry, kinds)
        super(format(MESSAGE, source: entry.source, code: entry.code, kind: entry.kind, known: kinds.names.join(', ')))
      end
    end
  end
end
