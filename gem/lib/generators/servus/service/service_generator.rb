# frozen_string_literal: true

require_relative '../namespacing'

module Servus
  module Generators
    # Generates a service and its spec.
    #
    # @example
    #   rails g servus:service treasury/transfer_gold from_account amount:integer
    #
    #   app/services/treasury/transfer_gold/service.rb
    #   spec/services/treasury/transfer_gold/service_spec.rb
    class ServiceGenerator < Rails::Generators::NamedBase
      include Namespacing

      # A keyword argument of the service, with the JSON Schema type it was given.
      Parameter = Struct.new(:name, :type) do
        # The parameter's JSON Schema, as Ruby source for the template.
        def schema
          type ? "{ type: '#{type}' }" : '{}'
        end
      end

      source_root File.expand_path('templates', __dir__)

      argument :parameters, type: :array, default: [], banner: 'name[:type]'

      class_option :no_docs,
                   type: :boolean,
                   default: false,
                   desc: 'Skip documentation comments in generated files'

      # Writes the service class and its spec.
      #
      # @return [void]
      def create_service_file
        template 'service.rb.erb', service_path
        template 'service_spec.rb.erb', service_spec_path
      end

      private

      def service_path
        File.join(Servus.config.services_dir, file_path, 'service.rb')
      end

      def service_spec_path
        File.join(Servus.config.tests_dir, spec_dir, file_path, 'service_spec.rb')
      end

      def spec_dir
        Servus.config.services_dir.delete_prefix('app/')
      end

      def service_class_name
        "#{class_name}::Service"
      end

      # The modules the class is written inside: the namespace and the
      # service's own module, as the class is always named +Service+.
      def modules
        class_name.split('::')
      end

      # The +name[:type]+ arguments, as {Parameter}s.
      def service_parameters
        @service_parameters ||= parameters.map { |parameter| Parameter.new(*parameter.split(':')) }
      end

      def parameter_names
        service_parameters.map(&:name)
      end

      # The parameter list of the service's +initialize+, or nil when the
      # service takes no arguments.
      #
      # @example
      #   keyword_parameters # => "(user:, amount:)"
      def keyword_parameters
        return if parameters.empty?

        keywords = parameter_names.map { |name| "#{name}:" }
        "(#{keywords.join(', ')})"
      end

      # The argument list of an example call, or nil when the service takes no
      # arguments. Each argument is passed +value+, or a variable of its own
      # name when no value is given.
      #
      # @example
      #   call_arguments('value') # => "(user: value, amount: value)"
      #   call_arguments          # => "(user: user, amount: amount)"
      def call_arguments(value = nil)
        return if parameters.empty?

        arguments = parameter_names.map { |name| "#{name}: #{value || name}" }
        "(#{arguments.join(', ')})"
      end
    end
  end
end
