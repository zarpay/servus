# frozen_string_literal: true

require 'did_you_mean'

require_relative '../../servus/code_catalog'

module RuboCop
  module Cop
    module Servus
      # Every code a service, controller or spec names is in the code catalog.
      # A misspelt code otherwise raises only when that path runs.
      #
      # Full codes are checked where Servus needs one: `decline`, `error!`,
      # `rescue_from ... use:` and `servus_declined_response`. A group is also
      # accepted where Servus takes one: a controller's `on.decline`, and the
      # `be_declined` and `raise_service_error` matchers.
      #
      # The catalog is read from CatalogPaths. With no catalog file there,
      # the cop checks nothing.
      #
      # @example
      #   # bad (the catalog has treasury.insufficient_funds)
      #   decline(:"treasury.insufficent_funds")
      #
      #   # good
      #   decline(:"treasury.insufficient_funds")
      class KnownCode < Base
        MSG_CODE  = '`%<name>s` is not a code in the code catalog.%<hint>s'
        MSG_GROUP = '`%<name>s` is not a code or group in the code catalog.%<hint>s'

        FULL_CODE_METHODS     = %i[decline error! servus_declined_response].freeze
        CODE_OR_GROUP_METHODS = %i[be_declined raise_service_error].freeze

        RESTRICT_ON_SEND = (FULL_CODE_METHODS + CODE_OR_GROUP_METHODS + %i[rescue_from]).freeze

        def on_send(node)
          return if catalog.codes.empty?

          names, groups_allowed = names_in(node)
          check_names(names, groups_allowed:)
        end

        private

        # The name nodes a call gives, and whether a group may stand for a code.
        def names_in(node)
          if node.method?(:rescue_from)
            [use_option(node), false]
          elsif node.receiver
            # A controller handler: on.decline(...)
            node.method?(:decline) ? [node.arguments, true] : [[], false]
          else
            groups_allowed = CODE_OR_GROUP_METHODS.include?(node.method_name)
            [node.arguments.first(1), groups_allowed]
          end
        end

        def use_option(node)
          options = node.last_argument
          return [] unless options&.hash_type?

          use = options.pairs.find { |pair| pair.key.sym_type? && pair.key.value == :use }
          use ? [use.value] : []
        end

        def check_names(nodes, groups_allowed:)
          nodes.each do |name_node|
            next unless name_node.sym_type?

            check_name(name_node, groups_allowed:)
          end
        end

        def check_name(name_node, groups_allowed:)
          name = name_node.value.to_s
          return if catalog.codes.include?(name)
          return if groups_allowed && catalog.groups.include?(name)

          template = groups_allowed ? MSG_GROUP : MSG_CODE
          message  = format(template, name:, hint: hint_for(name))

          add_offense(name_node, message:)
        end

        def hint_for(name)
          suggestion = DidYouMean::SpellChecker.new(dictionary: catalog.codes).correct(name).first
          return '' unless suggestion

          " Did you mean `#{suggestion}`?"
        end

        def catalog
          @catalog ||= RuboCop::Servus::CodeCatalog.read(catalog_files)
        end

        def catalog_files
          base_directory = config.base_dir_for_path_parameters
          patterns       = cop_config.fetch('CatalogPaths', [])

          patterns.flat_map do |pattern|
            Dir.glob(File.expand_path(pattern, base_directory))
          end.sort
        end
      end
    end
  end
end
