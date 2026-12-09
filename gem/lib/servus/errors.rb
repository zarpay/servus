# frozen_string_literal: true

require 'yaml'
require 'did_you_mean'

require_relative 'error'
require_relative 'errors/exceptions'
require_relative 'errors/kinds'
require_relative 'errors/entry'
require_relative 'errors/message'
require_relative 'errors/loader'
require_relative 'errors/catalog'

module Servus
  # The error catalog: the codes a team has declared, and how a failure is
  # turned into a {Servus::Error} from one.
  #
  # @see Servus::Errors::Catalog
  module Errors
    # The catalog of errors Servus itself fails with.
    BUILT_IN = File.expand_path('errors/built_in.yml', __dir__)

    class << self
      # Replaces the catalog, mainly for tests.
      attr_writer :catalog

      # The catalog in use, read from +config.errors_path+ the first time it is needed.
      #
      # @return [Servus::Errors::Catalog]
      def catalog
        @catalog ||= reload!
      end

      # Reads the catalog from disk again.
      #
      # @return [Servus::Errors::Catalog]
      def reload!
        @catalog = Catalog.load(files)
      end

      # The catalog files +config.errors_path+ matches, relative paths being
      # taken from +config.root+.
      #
      # @return [Array<String>]
      def files
        Dir.glob(File.expand_path(Servus.config.errors_path, Servus.config.root))
      end

      # Builds the error for a failure, from the full code of a catalog entry.
      #
      # @param code [Symbol, String] a full catalog code, such as +:"treasury.insufficient_funds"+
      # @param attributes [Hash] +message+, +data+, +cause+ and +guard+, as {Servus::Error#initialize} takes them
      # @return [Servus::Error]
      # @raise [UnknownCodeError] for a code that is not in the catalog
      def build(code, **attributes)
        entry = verify_code!(code)

        Error.new(code: entry.code, kind: entry.kind, entry: entry, **attributes)
      end

      # @param code [Symbol, String]
      # @return [Entry] the catalog entry for a full code
      # @raise [UnknownCodeError] when the catalog has no such code
      def verify_code!(code)
        catalog[code] || raise(UnknownCodeError.for(code, catalog))
      end

      # A name +on.failure+ and {Servus::Error#matches?} accept: a full code,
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
