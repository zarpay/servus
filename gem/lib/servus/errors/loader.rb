# frozen_string_literal: true

module Servus
  module Errors
    # Reads catalog files into a {Catalog}, refusing what is malformed or
    # contradictory and noting what is merely suspect.
    #
    # @api private
    class Loader
      # @param paths [Array<String>]
      def initialize(paths)
        @paths = paths
        @entries = {}
        @statuses = {}
        @status_sources = {}
        @warnings = []
      end

      # @return [Catalog]
      # @raise [InvalidCatalogError]
      def catalog
        documents = @paths.to_h { |path| [path, read(path)] }
        documents.each { |path, document| read_kinds(document['kinds'], path) }
        kinds = Kinds.new(@statuses)
        documents.each { |path, document| read_group(document['errors'], [], path) }

        check_entries(kinds)
        Catalog.new(entries: @entries.values, kinds: kinds, warnings: @warnings)
      end

      private

      def read(path)
        document = YAML.safe_load_file(path, aliases: true) || {}
        return document if document.is_a?(Hash) && (document.keys - %w[kinds errors]).empty?

        raise InvalidCatalogError, "#{path}: the top level may hold only `kinds` and `errors`"
      rescue Psych::SyntaxError => e
        raise InvalidCatalogError, "#{path}: #{e.message}"
      end

      def read_kinds(kinds, path)
        (kinds || {}).each do |kind, status|
          kind = kind.to_sym
          if @statuses.key?(kind) && @statuses[kind] != status
            raise InvalidCatalogError,
                  "kind #{kind} is given status #{@statuses[kind]} in #{@status_sources[kind]} and #{status} in #{path}"
          end

          @statuses[kind] = status
          @status_sources[kind] = path
        end
      end

      def read_group(group, segments, path)
        (group || {}).each do |name, value|
          location = [*segments, name.to_s]
          refuse_reserved_group!(location, path)
          refuse_scalar!(value, location, path)

          next add_entry(location.join('.'), value, path) if value.key?('kind')

          refuse_reserved_name!(location, path)
          read_group(value, location, path)
        end
      end

      def refuse_scalar!(value, location, path)
        return if value.is_a?(Hash)

        raise InvalidCatalogError, "#{path}: #{location.join('.')} must be an entry or a group"
      end

      # Codes under `servus` are the ones Servus ships.
      def refuse_reserved_group!(location, path)
        return unless location == ['servus'] && path != BUILT_IN

        raise InvalidCatalogError, "#{path}: the `servus` group is reserved for the errors Servus ships"
      end

      def refuse_reserved_name!(location, path)
        return unless Catalog::ENTRY_KEYS.include?(location.last)

        raise InvalidCatalogError,
              "#{path}: #{location.join('.')} is not a valid group name, and its parent has no `kind`. " \
              'An entry needs a `kind`; a group cannot be named kind, description, message or data.'
      end

      def add_entry(code, attributes, path)
        refuse_unknown_keys!(code, attributes, path)
        if @entries.key?(code)
          raise InvalidCatalogError, "#{code} is declared in both #{@entries[code].source} and #{path}"
        end

        @entries[code] = Entry.new(code: code.to_sym, source: path, **attributes.transform_keys(&:to_sym))
                              .tap { |entry| entry.kind = entry.kind.to_sym }
      end

      def refuse_unknown_keys!(code, attributes, path)
        unknown = attributes.keys - Catalog::ENTRY_KEYS
        return if unknown.empty?

        raise InvalidCatalogError,
              "#{path}: #{code} has unknown keys #{unknown.join(', ')}. " \
              'An entry is a leaf: it cannot hold other entries.'
      end

      def check_entries(kinds)
        @entries.each_value do |entry|
          refuse_unknown_kind!(entry, kinds)
          @warnings << "#{entry.code} has no message for the default locale" unless default_message?(entry)
        end

        (@entries.values.flat_map(&:groups).uniq & kinds.names.map(&:to_s)).each do |name|
          @warnings << "group #{name} has the same name as a kind; handlers match the group first"
        end
      end

      def refuse_unknown_kind!(entry, kinds)
        return if kinds.known?(entry.kind)

        raise InvalidCatalogError,
              "#{entry.source}: #{entry.code} has unknown kind #{entry.kind}. Known: #{kinds.names.join(', ')}"
      end

      def default_message?(entry)
        case entry.message
        when Hash then entry.message.key?(I18n.default_locale.to_s) || entry.message.key?(I18n.default_locale)
        when String then true
        else I18n.exists?(:"servus.errors.#{entry.code}", I18n.default_locale)
        end
      end
    end
  end
end
