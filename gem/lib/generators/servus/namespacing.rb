# frozen_string_literal: true

module Servus
  module Generators
    # Writes a template's class inside nested modules, one for each part of
    # its namespace.
    module Namespacing
      private

      def within(modules, &)
        concat(modules.reverse.inject(capture(&)) { |content, name| "module #{name}\n#{indent(content)}end\n" })
      end
    end
  end
end
