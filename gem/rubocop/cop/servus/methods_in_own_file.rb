# frozen_string_literal: true

module RuboCop
  module Cop
    module Servus
      # A module gets its methods in the file named after it. A file never
      # reopens another module, such as the `Servus` namespace, to add
      # methods to it.
      #
      # A method may be defined in a module named after the file, in anything
      # nested inside that module, in a class, or in a block such as
      # `Struct.new do ... end`. Methods on a namespace go
      # in the namespace's own file (`Servus.config` in `lib/servus.rb`).
      #
      # @example
      #   # bad: lib/servus/context.rb
      #   module Servus
      #     def self.with_context(...); end
      #   end
      #
      #   # good: lib/servus.rb
      #   module Servus
      #     class << self
      #       def with_context(...); end
      #     end
      #   end
      class MethodsInOwnFile < Base
        MSG = 'Define methods of `%<name>s` in its own file, %<file>s.rb, not here.'

        def on_def(node)
          check(node)
        end
        alias on_defs on_def

        private

        def check(node)
          owner = node.each_ancestor(:class, :module, :block).first
          return unless owner&.module_type?
          return if named_after_file?(node)

          name = owner.identifier.short_name.to_s
          add_offense(node.loc.keyword, message: format(MSG, name: name, file: underscore(name)))
        end

        # Whether the method sits inside the module or class the file is named after.
        def named_after_file?(node)
          stem = File.basename(processed_source.file_path.to_s, '.rb')

          node.each_ancestor(:class, :module).any? { |scope| underscore(scope.identifier.short_name) == stem }
        end

        def underscore(name)
          name.to_s.gsub(/([a-z\d])([A-Z])/, '\1_\2').gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2').downcase
        end
      end
    end
  end
end
