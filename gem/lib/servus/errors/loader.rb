# frozen_string_literal: true

module Servus
  module Errors
    # Reads catalog files into a {Catalog}.
    #
    # Under +errors+, a hash with a +kind+ key is an entry and any other hash
    # is a group. An entry's code is the dotted path to it.
    #
    # @api private
    class Loader
      # The keys an entry takes.
      ENTRY_KEYS = %i[kind message description data].freeze

      # @param paths [Array<String>] YAML files
      def initialize(paths)
        @documents = paths.to_h { |path| [path, read(path)] }
      end

      # @return [Catalog]
      # @raise [InvalidCatalogError]
      def catalog
        refuse_duplicate_codes!
        refuse_unknown_kinds!

        Catalog.new(entries: entries, kinds: kinds)
      end

      private

      def read(path)
        YAML.safe_load_file(path, aliases: true) || {}
      end

      def kinds
        @kinds ||= Kinds.new(declared_statuses)
      end

      # Every file's +kinds+ together. A later file's status for a kind wins.
      def declared_statuses
        @documents.values.reduce({}) { |statuses, document| statuses.merge(document['kinds'].to_h) }
      end

      def entries
        @entries ||= @documents.flat_map { |path, document| entries_in(document['errors'], path) }
      end

      # Walks a group, building an entry for each one found at any depth.
      def entries_in(group, path, parent_code = nil)
        return [] if group.nil? && parent_code.nil?

        refuse_malformed_group!(group, path, parent_code)

        group.flat_map do |name, value|
          code = [parent_code, name].compact.join('.')

          entry?(value) ? build_entry(code, value, path) : entries_in(value, path, code)
        end
      end

      def entry?(value)
        value.is_a?(Hash) && value.key?('kind')
      end

      def build_entry(code, attributes, path)
        attributes = attributes.transform_keys(&:to_sym)
        refuse_unknown_keys!(code, attributes, path)
        refuse_malformed_kind!(code, attributes, path)
        refuse_localized_message!(code, attributes, path)

        Entry.new(**attributes, code: code.to_sym, kind: attributes[:kind].to_sym, source: path)
      end

      # A group holds only entries and groups, each a Hash. Anything else is
      # an entry that lost its kind, or a group left empty.
      def refuse_malformed_group!(group, path, code)
        return refuse_malformed_errors!(group, path) if code.nil?

        unless group.is_a?(Hash) && !group.empty?
          raise InvalidCatalogError, "#{path}: #{code} is empty. An entry needs kind:, and a group needs entries."
        end
        return if group.values.all?(Hash)

        raise InvalidCatalogError,
              "#{path}: #{code} has no kind:. An entry takes #{entry_keys}; " \
              'a group holds only entries and groups.'
      end

      def refuse_malformed_errors!(errors, path)
        return if errors.is_a?(Hash)

        raise InvalidCatalogError, "#{path}: errors: must hold groups and entries, not #{errors.inspect}."
      end

      def refuse_unknown_keys!(code, attributes, path)
        unknown = attributes.keys - ENTRY_KEYS
        return if unknown.empty?

        raise InvalidCatalogError,
              "#{path}: #{code} has #{unknown.map { |key| "#{key}:" }.join(', ')}, which an entry does not take. " \
              "An entry takes #{entry_keys}."
      end

      def refuse_malformed_kind!(code, attributes, path)
        return if attributes[:kind].is_a?(String) && !attributes[:kind].empty?

        raise InvalidCatalogError, "#{path}: #{code} has kind: #{attributes[:kind].inspect}, where a kind's name goes."
      end

      def entry_keys
        ENTRY_KEYS.map { |key| "#{key}:" }.join(', ')
      end

      # Translations live in locale files, so a message has one form.
      def refuse_localized_message!(code, attributes, path)
        return if attributes[:message].nil? || attributes[:message].is_a?(String)

        raise InvalidCatalogError,
              "#{path}: #{code} has a message that is not a String. Write the message in the default " \
              "language here, and its translations in your locale files under servus.errors.#{code}."
      end

      def refuse_duplicate_codes!
        duplicates = entries.group_by(&:code).values.find { |same_code| same_code.size > 1 }

        raise DuplicateCodeError.new(*duplicates.first(2)) if duplicates
      end

      def refuse_unknown_kinds!
        unknown = entries.find { |entry| !kinds.known?(entry.kind) }

        raise UnknownKindError.new(unknown, kinds) if unknown
      end
    end
  end
end
