# frozen_string_literal: true

module RuboCop
  module Cop
    module Servus
      # Each example makes exactly one top-level assertion.
      #
      # An assertion is a receiver-less `expect`, `is_expected`, or an
      # `expect_*` call such as RuboCop's `expect_offense`. Calls nested inside
      # an assertion's arguments or block, as in
      # `expect { expect(x).to ... }.to raise_error`, are part of it.
      # `expect_correction` completes the `expect_offense` before it, so it
      # is not counted on its own.
      #
      # @example
      #   # bad
      #   it 'builds the reason' do
      #     expect(reason.code).to eq(:not_found)
      #     expect(reason.kind).to eq(:not_found)
      #   end
      #
      #   # good
      #   it 'has the code' do
      #     expect(reason.code).to eq(:not_found)
      #   end
      #
      #   it 'has the kind' do
      #     expect(reason.kind).to eq(:not_found)
      #   end
      class OneAssertionPerExample < Base
        MSG       = 'Make exactly one assertion per example (found %<count>d).'
        ASSERTION = /\A(?:expect(?:_\w+)?|is_expected)\z/
        EXAMPLES  = %i[it specify example].freeze
        COMPLETES = %i[expect_correction expect_no_corrections].freeze

        def on_block(node)
          call = node.send_node
          return if call.receiver || !EXAMPLES.include?(call.method_name)

          count = count_assertions(node.body)
          return if count == 1

          add_offense(call.loc.selector, message: format(MSG, count: count))
        end
        alias on_numblock on_block

        private

        def count_assertions(node)
          return 0 unless node.is_a?(::RuboCop::AST::Node)
          return 1 if assertion?(node)

          node.children.sum { |child| count_assertions(child) }
        end

        def assertion?(node)
          call = node.block_type? || node.numblock_type? ? node.send_node : node

          call.send_type? && call.receiver.nil? && !COMPLETES.include?(call.method_name) &&
            ASSERTION.match?(call.method_name.to_s)
        end
      end
    end
  end
end
