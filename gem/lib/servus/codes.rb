# frozen_string_literal: true

require 'yaml'
require 'did_you_mean'

require_relative 'reason'
require_relative 'codes/exceptions'
require_relative 'codes/kinds'
require_relative 'codes/entry'
require_relative 'codes/message'
require_relative 'codes/loader'
require_relative 'codes/catalog'

module Servus
  # The code catalog: the codes a team has declared, and how a decline is
  # turned into a {Servus::Reason} from one.
  #
  # @see Servus::Codes::Catalog
  module Codes
    class << self
      # Replaces the catalog, mainly for tests.
      attr_writer :catalog

      # The catalog in use, read from +config.codes_path+ the first time it is needed.
      #
      # @return [Servus::Codes::Catalog]
      def catalog
        @catalog ||= reload!
      end

      # Reads the catalog from disk again.
      #
      # @return [Servus::Codes::Catalog]
      def reload!
        @catalog = Catalog.load(files)
      end

      # The catalog files +config.codes_path+ matches, relative paths being
      # taken from +config.root+.
      #
      # @return [Array<String>]
      def files
        Dir.glob(File.expand_path(Servus.config.codes_path, Servus.config.root))
      end

      # Builds the reason for a decline, from the full code of a catalog entry.
      #
      # @param code [Symbol, String] a full catalog code, such as +:"treasury.insufficient_funds"+
      # @param attributes [Hash] +message+, +data+ and +cause+, as {Servus::Reason#initialize} takes them
      # @return [Servus::Reason]
      # @raise [UnknownCodeError] for a code that is not in the catalog
      def build(code, **attributes)
        entry = verify_code!(code)

        Reason.new(code: entry.code, kind: entry.kind, entry: entry, **attributes)
      end

      # @param code [Symbol, String]
      # @return [Entry] the catalog entry for a full code
      # @raise [UnknownCodeError] when the catalog has no such code
      def verify_code!(code)
        entry = catalog[code]
        raise UnknownCodeError.for(code, catalog) if entry.nil?

        entry
      end

      # A name +on.decline+ and {Servus::Reason#matches?} accept: a full code,
      # or a group of codes.
      #
      # @param name [Symbol, String]
      # @return [Symbol]
      # @raise [UnknownCodeError] when it is neither
      def verify_name!(name)
        raise UnknownCodeError.for(name, catalog) unless catalog[name] || catalog.group?(name)

        name.to_sym
      end

      # @param kind [Symbol, String]
      # @return [Symbol]
      # @raise [ArgumentError] for a kind the catalog does not define
      def verify_kind!(kind)
        unless catalog.kinds.known?(kind)
          raise ArgumentError, "#{kind.inspect} is not a kind. Known: #{catalog.kinds.names.join(', ')}"
        end

        kind.to_sym
      end
    end
  end
end
