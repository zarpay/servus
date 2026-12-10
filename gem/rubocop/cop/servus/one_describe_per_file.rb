# frozen_string_literal: true

module RuboCop
  module Cop
    module Servus
      # A spec file has exactly one top-level `describe`, and defines no
      # top-level classes or modules. Test services and helpers go inside the
      # `describe` (with `stub_const` where they need a name), or in
      # `spec/spec_support/`.
      #
      # @example
      #   # bad
      #   class FakeUser; end
      #
      #   RSpec.describe Servus::Base do; end
      #
      #   # good
      #   RSpec.describe Servus::Base do
      #     before { stub_const('FakeUser', Class.new) }
      #   end
      class OneDescribePerFile < Base
        MSG_COUNT      = 'Define exactly one top-level `describe` per spec file (found %<count>d).'
        MSG_DEFINITION = "Don't define top-level classes or modules in a spec file; " \
                         'put them inside the describe or in spec/spec_support/.'

        def on_new_investigation
          nodes = top_level_nodes
          nodes.select { |node| node.class_type? || node.module_type? }
               .each { |node| add_offense(node.loc.keyword, message: MSG_DEFINITION) }

          check_describes(nodes.select { |node| describe_block?(node) })
        end

        private

        def check_describes(describes)
          return if describes.size == 1

          message = format(MSG_COUNT, count: describes.size)
          return add_global_offense(message) if describes.empty?

          describes.drop(1).each { |node| add_offense(node.send_node, message: message) }
        end

        def top_level_nodes
          root = processed_source.ast
          return [] unless root

          root.begin_type? ? root.children : [root]
        end

        def describe_block?(node)
          return false unless node.block_type?

          call = node.send_node
          call.method?(:describe) && (call.receiver.nil? || call.receiver.const_name == 'RSpec')
        end
      end
    end
  end
end
