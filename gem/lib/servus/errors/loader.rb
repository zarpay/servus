# frozen_string_literal: true

module Servus
  module Errors
    # Reads catalog files into a {Catalog}, and refuses a file that cannot be
    # used as written. Used by {Catalog.load}.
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
        @documents = {}
        paths.each do |path|
          @documents[path] = YAML.safe_load_file(path, aliases: true) || {}
        end
      end

      # @return [Catalog]
      # @raise [InvalidCatalogError]
      def catalog
        refuse_duplicate_codes!
        refuse_unknown_kinds!

        Catalog.new(entries: entries, kinds: kinds)
      end

      private

      def refuse_duplicate_codes!
        duplicates = entries.group_by(&:code).values.find { |same_code| same_code.size > 1 }
        return if duplicates.nil?

        raise DuplicateCodeError.new(duplicates[0], duplicates[1])
      end

      def refuse_unknown_kinds!
        unknown = entries.find { |entry| !kinds.known?(entry.kind) }
        return if unknown.nil?

        raise UnknownKindError.new(unknown, kinds)
      end

      def entries
        @entries ||= @documents.flat_map { |path, document| entries_in_file(document['errors'], path) }
      end

      # Every file's +kinds+ together. A later file's status for a kind wins.
      def kinds
        return @kinds if @kinds

        statuses = {}
        @documents.each_value do |document|
          statuses.merge!(document['kinds'].to_h)
        end

        @kinds = Kinds.new(statuses)
      end

      # The entries in one file's +errors+ section. A file may have none.
      def entries_in_file(errors, path)
        return [] if errors.nil?

        unless errors.is_a?(Hash)
          raise InvalidCatalogError, "#{path}: errors: must hold groups and entries, not #{errors.inspect}."
        end

        entries_in_group(errors, path, nil)
      end

      # Walks a group, building an entry for each one found at any depth.
      # +parent_code+ is the group's own code, nil for the +errors+ section.
      def entries_in_group(group, path, parent_code)
        group.flat_map do |name, value|
          code = [parent_code, name].compact.join('.')

          if value.is_a?(Hash) && value.key?('kind')
            build_entry(code, value, path)
          else
            refuse_malformed_group!(value, path, code)
            entries_in_group(value, path, code)
          end
        end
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
        if !group.is_a?(Hash) || group.empty?
          raise InvalidCatalogError, "#{path}: #{code} is empty. An entry needs kind:, and a group needs entries."
        end
        return if group.values.all?(Hash)

        raise InvalidCatalogError,
              "#{path}: #{code} has no kind:. An entry takes #{entry_keys}; " \
              'a group holds only entries and groups.'
      end

      def refuse_unknown_keys!(code, attributes, path)
        unknown = attributes.keys - ENTRY_KEYS
        return if unknown.empty?

        unknown_keys = unknown.map { |key| "#{key}:" }.join(', ')

        raise InvalidCatalogError,
              "#{path}: #{code} has #{unknown_keys}, which an entry does not take. " \
              "An entry takes #{entry_keys}."
      end

      def refuse_malformed_kind!(code, attributes, path)
        kind = attributes[:kind]
        return if kind.is_a?(String) && !kind.empty?

        raise InvalidCatalogError, "#{path}: #{code} has kind: #{kind.inspect}, where a kind's name goes."
      end

      # Translations live in locale files, so a message has one form.
      def refuse_localized_message!(code, attributes, path)
        message = attributes[:message]
        return if message.nil? || message.is_a?(String)

        raise InvalidCatalogError,
              "#{path}: #{code} has a message that is not a String. Write the message in the default " \
              "language here, and its translations in your locale files under servus.errors.#{code}."
      end

      # The keys an entry takes, as they are written in a file: "kind:, message:, ...".
      def entry_keys
        ENTRY_KEYS.map { |key| "#{key}:" }.join(', ')
      end
    end
  end
end
