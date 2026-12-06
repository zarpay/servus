# frozen_string_literal: true

require 'yaml'
require 'did_you_mean'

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
      # The keys of an entry. A group cannot be named after one.
      ENTRY_KEYS = %w[kind description message data].freeze

      # @return [Servus::Errors::Kinds]
      attr_reader :kinds

      # @return [Array<String>] problems worth fixing that do not stop the catalog loading
      attr_reader :warnings

      # Reads every file +paths+ names, on top of the errors Servus ships.
      #
      # @param paths [Array<String>] YAML files
      # @return [Catalog]
      # @raise [InvalidCatalogError] when a file is malformed or two files disagree
      def self.load(paths)
        Loader.new([BUILT_IN, *paths]).catalog
      end

      # @param entries [Array<Entry>]
      # @param kinds [Kinds]
      # @param warnings [Array<String>]
      def initialize(entries: [], kinds: Kinds.new, warnings: [])
        @entries = entries.to_h { |entry| [entry.code, entry] }.freeze
        @groups = entries.flat_map(&:groups).uniq.freeze
        @kinds = kinds
        @warnings = warnings.freeze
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

      # @param name [Symbol, String]
      # @return [Boolean] whether any code sits under +name+
      def group?(name)
        @groups.include?(name.to_s)
      end

      # Finds an entry by full code, or by short code looked up from
      # +namespace+ outwards, as Ruby looks up a constant.
      #
      # @param name [Symbol, String] a code; one with a dot is always a full code
      # @param namespace [String, nil] a dotted path, such as +"treasury.transfers"+
      # @return [Entry, nil]
      #
      # @example
      #   catalog.resolve(:insufficient_funds, namespace: 'treasury.transfers')
      #   # tries treasury.transfers.insufficient_funds, treasury.insufficient_funds, insufficient_funds
      def resolve(name, namespace: nil)
        name = name.to_s
        return self[name] if name.include?('.') || namespace.to_s.empty?

        @resolved[[namespace, name]] ||= lookup(name, namespace.to_s.split('.'))
      end

      # @param name [Symbol, String] a code that did not resolve
      # @return [Array<Symbol>] codes it may have been meant to be
      def suggestions(name)
        spellings = codes.to_h { |code| [code, [code.to_s, code.to_s.split('.').last]] }
        near = [name.to_s, *DidYouMean::SpellChecker.new(dictionary: spellings.values.flatten).correct(name)]
        codes.select { |code| spellings[code].intersect?(near) }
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
