# frozen_string_literal: true

module RuboCop
  module Cop
    module Servus
      # A service or guard has no `initialize` of its own. Servus builds the
      # constructor from the `arguments` schema, and a handwritten one raises
      # Servus::InitializerDefinedError on the first call.
      #
      # @example
      #   # bad
      #   class Treasury::Open::Service < ApplicationService
      #     def initialize(house:)
      #       @house = house
      #     end
      #   end
      #
      #   # good
      #   class Treasury::Open::Service < ApplicationService
      #     schema arguments: {
      #       type: 'object',
      #       required: %w[house],
      #       properties: { house: { type: 'string' } }
      #     }
      #   end
      class NoInitialize < Base
        MSG = 'Declare arguments in `schema arguments:`. Servus builds `initialize` from it.'

        def on_def(node)
          return unless node.method?(:initialize)

          owner = node.each_ancestor(:class, :sclass, :module).first
          return unless owner&.class_type?
          return unless servus_class?(owner)

          add_offense(node)
        end

        private

        def servus_class?(class_node)
          superclass = class_node.parent_class
          return false unless superclass&.const_type?

          name = superclass.const_name.delete_prefix('::')

          base_classes.include?(name) || name.end_with?('::Service')
        end

        def base_classes
          cop_config.fetch('BaseClasses', [])
        end
      end
    end
  end
end
