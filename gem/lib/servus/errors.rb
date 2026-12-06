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
        @catalog ||= Catalog.load(files)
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

      # Builds the error for a failure that names a catalog code, or only a kind.
      #
      # @param name [Symbol, nil] a catalog code, or a kind
      # @param kind [Symbol, nil] the kind of a failure that names no code
      # @param from [Class, nil] the class a short code is looked up from
      # @param attributes [Hash] +message+, +data+, +cause+ and +guard+, as {Servus::Error#initialize} takes them
      # @return [Servus::Error]
      # @raise [UnknownCodeError] for a name that is neither a code nor a kind
      # @raise [UncataloguedError] for a failure without a code when the catalog is strict
      def build(name = nil, kind: nil, from: nil, **attributes)
        entry = catalog.resolve(name, namespace: namespace_of(from)) if name
        return Error.new(code: entry.code, kind: entry.kind, entry:, **attributes) if entry

        uncatalogued(kind || name, **attributes)
      end

      # The dotted path short codes are looked up from, for a class: its
      # enclosing modules. +Treasury::Transfers::Create::Service+ gives
      # +"treasury.transfers.create"+.
      #
      # @param klass [Class, nil]
      # @return [String] empty for no class, or one outside any module
      def namespace_of(klass)
        klass&.name.to_s.deconstantize.underscore.tr('/', '.')
      end

      private

      # An error that has no catalog entry: its kind stands in for the code.
      def uncatalogued(kind, **attributes)
        raise UnknownCodeError.new(kind, catalog.suggestions(kind)) unless catalog.kinds.known?(kind)
        raise UncataloguedError, kind if Servus.config.error_catalog == :strict

        Error.new(code: kind, kind:, **attributes)
      end
    end
  end
end
