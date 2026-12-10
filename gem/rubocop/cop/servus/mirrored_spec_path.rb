# frozen_string_literal: true

module RuboCop
  module Cop
    module Servus
      # A spec file mirrors the file it tests, and describes the constant that
      # file is named after.
      #
      #   spec/servus/errors/catalog_spec.rb -> lib/servus/errors/catalog.rb, Servus::Errors::Catalog
      #   spec/rubocop/cop/servus/x_spec.rb  -> rubocop/cop/servus/x.rb
      #
      # A large spec may be split by aspect, named after the file and the
      # aspect: `spec/servus/base_events_spec.rb` tests `lib/servus/base.rb`.
      # Folders that don't mirror a file (requests, integration, ...) are
      # excluded in `.rubocop.yml`.
      class MirroredSpecPath < Base
        MSG_NO_FILE = "%<spec>s doesn't mirror a file: expected %<file>s, " \
                      'or a file its name starts with, to exist.'
        MSG_NAME  = 'Describe the constant %<file>s is named after: expected one ending in `%<expected>s`.'
        SPEC_PATH = %r{\Aspec/(.+)_spec\.rb\z}
        ROOTS     = ['lib/', ''].freeze

        def on_new_investigation
          match = SPEC_PATH.match(relative_path)
          return unless match

          file = tested_file(match[1])
          return add_global_offense(format(MSG_NO_FILE, spec: relative_path, file: "lib/#{match[1]}.rb")) unless file

          check_describe(file)
        end

        private

        # The file the spec tests: its own path, or that path with trailing
        # `_aspect` words removed, under lib/ or the project root.
        def tested_file(stem)
          candidates(stem).product(ROOTS)
                          .map { |candidate, root| "#{root}#{candidate}.rb" }
                          .find { |path| File.exist?(File.join(base_dir, path)) }
        end

        def candidates(stem)
          directory, _, name = stem.rpartition('/')
          words              = name.split('_')
          prefix             = directory.empty? ? '' : "#{directory}/"

          words.size.downto(1).map { |count| "#{prefix}#{words.first(count).join('_')}" }
        end

        def check_describe(file)
          node = describe_node
          return unless node

          expected  = File.basename(file, '.rb')
          described = node.send_node.first_argument
          return if described&.const_type? && underscore(described.short_name) == expected

          add_offense(described || node.send_node, message: format(MSG_NAME, file: file, expected: camelize(expected)))
        end

        def describe_node
          root  = processed_source.ast
          nodes = root&.begin_type? ? root.children : [root].compact

          nodes.find { |node| node.block_type? && node.send_node.method?(:describe) }
        end

        def base_dir
          config.base_dir_for_path_parameters
        end

        def relative_path
          File.expand_path(processed_source.file_path.to_s).delete_prefix("#{File.expand_path(base_dir)}/")
        end

        def underscore(name)
          name.to_s.gsub(/([a-z\d])([A-Z])/, '\1_\2').gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2').downcase
        end

        def camelize(name)
          name.split('_').map(&:capitalize).join
        end
      end
    end
  end
end
