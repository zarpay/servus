# frozen_string_literal: true

module Servus
  module Generators
    # Used by the service and guard generators, which take the class's
    # arguments as +name[:type]+ parameters, to write its +arguments+ schema
    # and example calls.
    #
    # The generator declares the +parameters+ argument itself:
    #
    #   argument :parameters, type: :array, default: [], banner: 'name[:type]'
    module Parameters
      # An argument of the class, with the JSON Schema type it was given.
      Parameter = Struct.new(:name, :type) do
        # The argument's JSON Schema, as Ruby source for the template.
        def schema
          type ? "{ type: '#{type}' }" : '{}'
        end
      end

      private

      # The +name[:type]+ parameters, as {Parameter}s.
      def typed_parameters
        @typed_parameters ||= parameters.map { |parameter| Parameter.new(*parameter.split(':')) }
      end

      def parameter_names
        typed_parameters.map(&:name)
      end

      # The argument list of an example call, or nil when the class takes no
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
