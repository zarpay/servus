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

      class << self
        # Reads every file +paths+ names.
        #
        # @param paths [Array<String>] YAML files
        # @return [Catalog]
        # @raise [InvalidCatalogError] when two entries share a code or an entry's kind is unknown
        def load(paths)
          Loader.new(paths).catalog
        end
      end

      # @param entries [Array<Entry>]
      # @param kinds [Kinds]
      def initialize(entries: [], kinds: Kinds.new)
        @entries = entries.to_h { |entry| [entry.code, entry] }
        @kinds   = kinds
      end

      # @return [Array<Symbol>] every code, sorted
      def codes
        @entries.keys.sort
      end

      # @param code [Symbol, String] a full code
      # @return [Entry, nil]
      def [](code)
        @entries[code.to_s.to_sym]
      end

      # Whether +name+ is a group: the dotted path that some codes sit under.
      #
      # @param name [Symbol, String]
      # @return [Boolean]
      def group?(name)
        prefix = "#{name}."
        @entries.each_key.any? { |code| code.to_s.start_with?(prefix) }
      end

      # @param name [Symbol, String] a code that is not in the catalog
      # @return [Array<Symbol>] codes whose last segment is, or is spelled like, the last segment of +name+
      def suggestions(name)
        codes_by_short_name = codes.group_by { |code| short_name(code) }
        wanted              = short_name(name)
        spell_checker       = DidYouMean::SpellChecker.new(dictionary: codes_by_short_name.keys)
        similar_names       = spell_checker.correct(wanted)

        matching_names = [wanted] + similar_names
        matching_codes = matching_names.flat_map { |short| codes_by_short_name.fetch(short, []) }
        matching_codes.uniq
      end

      private

      # The last segment of a dotted code: +:"treasury.insufficient_funds"+
      # gives +"insufficient_funds"+.
      def short_name(code)
        code.to_s.split('.').last.to_s
      end
    end
  end
end
