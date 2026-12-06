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
      # @param paths [Array<String>] YAML files; a later file's kinds win
      def initialize(paths)
        @documents = paths.to_h { |path| [path, YAML.safe_load_file(path, aliases: true) || {}] }
      end

      # @return [Catalog]
      # @raise [InvalidCatalogError]
      def catalog
        refuse_duplicate_codes!
        refuse_unknown_kinds!

        Catalog.new(entries: entries, kinds: kinds)
      end

      private

      def kinds
        @kinds ||= Kinds.new(@documents.values.filter_map { |document| document['kinds'] }.reduce({}, :merge))
      end

      def entries
        @entries ||= @documents.flat_map { |path, document| entries_in(document['errors'], path) }
      end

      def entries_in(group, path, prefix = nil)
        group.to_h.flat_map do |name, value|
          code = [prefix, name].compact.join('.')
          value.key?('kind') ? entry(code, value, path) : entries_in(value, path, code)
        end
      end

      def entry(code, attributes, path)
        attributes = attributes.transform_keys(&:to_sym)
        Entry.new(**attributes, code: code.to_sym, kind: attributes[:kind].to_sym, source: path)
      end

      def refuse_duplicate_codes!
        first, second = entries.group_by(&:code).each_value.find { |declared| declared.size > 1 }
        raise DuplicateCodeError.new(first, second) if first
      end

      def refuse_unknown_kinds!
        unknown = entries.find { |entry| !kinds.known?(entry.kind) }
        raise UnknownKindError.new(unknown, kinds) if unknown
      end
    end
  end
end
