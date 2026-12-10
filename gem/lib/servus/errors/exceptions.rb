# frozen_string_literal: true

module Servus
  module Errors
    # A failure, a handler or a matcher named a code that is not in the
    # error catalog.
    class UnknownCodeError < StandardError
      MESSAGE    = '%<name>s is not a code in the error catalog.'
      SUGGESTION = ' Did you mean %<suggestions>s?'
      KIND       = ' It is a kind: name a catalog code whose kind is %<name>s, or match it with kind:.'

      class << self
        # @param name [Object] what was named
        # @param catalog [Catalog]
        # @return [UnknownCodeError]
        def for(name, catalog)
          suggestions = catalog.suggestions(name)
          message     = format(MESSAGE, name: name.inspect)
          message += format(SUGGESTION, suggestions: suggestions.map(&:inspect).join(', ')) if suggestions.any?
          message += format(KIND, name: name.inspect) if catalog.kinds.known?(name)

          new(message)
        end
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
