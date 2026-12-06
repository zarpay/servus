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
      def resolve(name, namespace: nil)
        code = candidates(name, namespace).find { |candidate| @entries.key?(candidate) }

        @entries[code]
      end

      # @param name [Symbol, String] a code that did not resolve
      # @return [Array<Symbol>] codes whose last segment is, or is spelled like, +name+
      def suggestions(name)
        codes_by_short_name = codes.group_by { |code| code.to_s.split('.').last }
        similar_names = DidYouMean::SpellChecker.new(dictionary: codes_by_short_name.keys).correct(name.to_s)

        codes_by_short_name.values_at(name.to_s, *similar_names).compact.flatten
      end

      private

      # The full codes +name+ could mean from +namespace+, nearest first.
      #
      #   candidates(:insufficient_funds, 'treasury.transfers')
      #   # => [:"treasury.transfers.insufficient_funds", :"treasury.insufficient_funds", :insufficient_funds]
      def candidates(name, namespace)
        scopes = namespace.to_s.split('.')

        scopes.size.downto(0).map { |depth| [*scopes.first(depth), name].join('.').to_sym }
      end
    end
  end
end
