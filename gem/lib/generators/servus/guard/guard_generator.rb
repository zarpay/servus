# frozen_string_literal: true

require_relative '../namespacing'
require_relative '../parameters'

module Servus
  module Generators
    # Generates a guard and its spec.
    #
    # @example
    #   rails g servus:guard treasury/sufficient_balance account amount:integer
    #
    #   app/guards/treasury/sufficient_balance_guard.rb
    #   spec/guards/treasury/sufficient_balance_guard_spec.rb
    class GuardGenerator < Rails::Generators::NamedBase
      include Namespacing
      include Parameters

      source_root File.expand_path('templates', __dir__)

      argument :parameters, type: :array, default: [], banner: 'name[:type]'

      class_option :no_docs,
                   type: :boolean,
                   default: false,
                   desc: 'Skip documentation comments in generated files'

      # Writes the guard class and its spec.
      #
      # @return [void]
      def create_guard_file
        template 'guard.rb.erb', guard_path
        template 'guard_spec.rb.erb', guard_spec_path
      end

      private

      # The name without the suffix, so +sufficient_balance_guard+ and
      # +sufficient_balance+ generate the same class.
      def file_name
        super.delete_suffix('_guard')
      end

      def guard_path
        File.join(Servus.config.guards_dir, "#{file_path}_guard.rb")
      end

      def guard_spec_path
        File.join(Servus.config.tests_dir, spec_dir, "#{file_path}_guard_spec.rb")
      end

      def spec_dir
        Servus.config.guards_dir.delete_prefix('app/')
      end

      def guard_class_name
        "#{class_name}Guard"
      end

      # The modules the class is written inside, one per folder of the name.
      def modules
        class_path.map(&:camelize)
      end

      # A placeholder catalog code, grouped by the guard's namespace:
      # +treasury/sufficient_balance+ suggests +treasury.sufficient_balance+.
      def example_code
        [*class_path, file_name].join('.')
      end
    end
  end
end
