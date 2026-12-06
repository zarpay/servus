# frozen_string_literal: true

module Servus
  module Errors
    # The errors a team has catalogued, read from YAML.
    #
    #   kinds:
    #     payment_required: 402
    #   errors:
    #     account_frozen:
    #       kind: conflict
    #     treasury:
    #       insufficient_funds:
    #         kind: unprocessable
    #         message: "Only %{available} gold dragons available"
    #
    # Under +errors+, a hash with a +kind+ key is an entry and any other hash
    # is a group. An entry's code is the dotted path to it.
    class Catalog
      # @return [Servus::Errors::Kinds]
      attr_reader :kinds

      # Reads every file +paths+ names, on top of the errors Servus ships.
      #
      # @param paths [Array<String>] YAML files
      # @return [Catalog]
      # @raise [InvalidCatalogError] when two entries share a code or an entry's kind is unknown
      def self.load(paths)
        Loader.new([BUILT_IN, *paths]).catalog
      end

      # @param entries [Array<Entry>]
      # @param kinds [Kinds]
      def initialize(entries: [], kinds: Kinds.new)
        @entries = entries.to_h { |entry| [entry.code, entry] }
        @kinds = kinds
        @resolved = {}
      end

      # @return [Array<Symbol>] every code, sorted
      def codes
        @entries.keys.sort
      end

      # @param code [Symbol, String] a full code
      # @return [Entry, nil]
      def [](code)
        @entries[code.to_sym]
      end

      # Finds an entry by looking +name+ up from +namespace+ outwards, as Ruby
      # looks up a constant. A full code is found from anywhere.
      #
      # @param name [Symbol, String] a code, full or relative to the namespace
      # @param namespace [String, nil] a dotted path, such as +"treasury.transfers"+
      # @return [Entry, nil]
      #
      # @example
      #   catalog.resolve(:insufficient_funds, namespace: 'treasury.transfers')
      #   # tries treasury.transfers.insufficient_funds, treasury.insufficient_funds, insufficient_funds
      def resolve(name, namespace: nil)
        @resolved[[namespace, name]] ||= lookup(name.to_s, namespace.to_s.split('.'))
      end

      # @param name [Symbol, String] a code that did not resolve
      # @return [Array<Symbol>] codes whose last segment is, or is spelled like, +name+
      def suggestions(name)
        short = codes.group_by { |code| code.to_s.split('.').last }
        near = DidYouMean::SpellChecker.new(dictionary: short.keys).correct(name.to_s)
        short.values_at(name.to_s, *near).compact.flatten
      end

      private

      def lookup(name, segments)
        segments.size.downto(0) do |length|
          entry = self[[*segments.first(length), name].join('.')]
          return entry if entry
        end
        nil
      end
    end
  end
end
