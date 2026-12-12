# frozen_string_literal: true

module Servus
  module Generators
    # Used by the event, guard and service generators' templates to write
    # the generated class inside one +module+ per part of its namespace, so
    # +treasury/gold_transferred+ comes out as
    #
    #   module Treasury
    #     class GoldTransferredEvent < Servus::Event
    #     end
    #   end
    module Namespacing
      private

      # Wraps the template text inside the block in the given modules,
      # outermost first, indenting it one level per module.
      def within(modules, &)
        content = capture(&)

        modules.reverse_each do |name|
          content = "module #{name}\n#{indent(content)}end\n"
        end

        concat(content)
      end
    end
  end
end
