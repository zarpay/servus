# frozen_string_literal: true

module Servus
  module Support
    # Builds a service or a guard from its +arguments+ schema. The schema is
    # the only place a class declares what it takes: Servus gives every
    # service and guard the same +initialize+, which sets one instance
    # variable per property, and a private reader for each.
    #
    # A class that writes its own +initialize+, or gets one from a library
    # such as Dry::Initializer, is refused the first time it is built.
    #
    # @example
    #   class Treasury::Deposit::Service < Servus::Base
    #     schema arguments: {
    #       type: 'object',
    #       required: %w[vault amount],
    #       properties: {
    #         vault: { type: 'object' },
    #         amount: { type: 'integer' },
    #         memo: { type: 'string', default: '' }
    #       }
    #     }
    #
    #     def call
    #       vault.deposit!(amount, memo: memo)
    #       complete(balance: vault.balance)
    #     end
    #   end
    #
    # @api private
    module Arguments
      # A property name that can be an instance variable and a method name.
      NAME = /\A[a-z_][a-zA-Z0-9_]*\z/

      # Where Ruby's own methods live. An argument's reader may replace one of
      # their private methods (+format+, +print+...) inside the class.
      RUBY_OWNERS = [Kernel, Object, BasicObject].freeze

      class << self
        # Builds an instance of +klass+ from +args+, after checking that
        # +klass+ uses Servus's +initialize+.
        #
        # @param klass [Class] a service or guard class
        # @param args [Hash] the arguments it was called with
        # @return [Object] the new instance
        # @raise [Servus::InitializerDefinedError] when +klass+ has its own +initialize+
        def build(klass, args)
          refuse_own_initialize!(klass)
          define_readers(klass)

          klass.send(:new, **args)
        end

        # The properties of the class's +arguments+ schema, by name. Empty
        # when the class declares no arguments.
        #
        # @param klass [Class]
        # @return [Hash{String => Hash}]
        def properties(klass)
          schema = klass.schema_for(:arguments)
          return {} if schema.nil?

          schema.fetch('properties', {})
        end

        # Raises for an argument the schema does not list, as Ruby does for an
        # unknown keyword.
        #
        # @param args [Hash] the arguments, by name
        # @param properties [Hash{String => Hash}]
        # @return [void]
        # @raise [ArgumentError]
        def refuse_unknown!(args, properties)
          unknown = args.keys.map(&:to_s) - properties.keys
          return if unknown.empty?

          word  = 'keyword'.pluralize(unknown.size)
          names = unknown.map { |key| ":#{key}" }.join(', ')

          raise ArgumentError, "unknown #{word}: #{names}"
        end

        # The value passed for a property, or its +default+ when none was.
        # The default is copied, so a +[]+ or +{}+ is not shared between calls.
        #
        # @param name [String] the property name
        # @param property [Hash] the property's schema
        # @param args [Hash] the arguments, by name
        # @return [Object]
        def value_for(name, property, args)
          key = name.to_sym
          return args[key] if args.key?(key)

          with_symbol_keys(property['default'])
        end

        # A copy of a schema default, with every Hash in it keyed by Symbols,
        # as a caller would write it. The schema itself keeps String keys.
        def with_symbol_keys(value)
          case value
          when Hash  then value.to_h { |key, item| [key.to_sym, with_symbol_keys(item)] }
          when Array then value.map { |item| with_symbol_keys(item) }
          else value.deep_dup
          end
        end

        private

        def refuse_own_initialize!(klass)
          owner = klass.instance_method(:initialize).owner
          return if owner == Arguments

          raise Servus::InitializerDefinedError,
                "#{klass.name} defines its own initialize (in #{owner}). Servus builds services " \
                'and guards from their arguments schema: declare each argument as a property of ' \
                '`schema arguments:` and remove initialize.'
        end

        # Defines a private reader for each property, once per class. Done on
        # first build rather than when the class loads, because the schema may
        # $ref fragments that are registered later in boot.
        def define_readers(klass)
          properties(klass).each_key do |name|
            check_name!(klass, name)
            next if reader_exists?(klass, name)

            klass.define_method(name) { instance_variable_get(:"@#{name}") }
            klass.send(:private, name)
          end
        end

        # True when the class, or a class it inherits from, already answers
        # +name+: a reader defined earlier, a +lazily+ resolver, or the
        # class's own method. Those win over a plain reader.
        def reader_exists?(klass, name)
          defined = klass.method_defined?(name) || klass.private_method_defined?(name)
          return false unless defined

          owner = klass.instance_method(name).owner
          !RUBY_OWNERS.include?(owner)
        end

        # A property must be a valid Ruby name, must not replace a public
        # method every object has (+hash+, +class+, +send+...), and must not
        # replace a method Servus gives every service or guard (+decline+,
        # +logger+...).
        def check_name!(klass, name)
          unless NAME.match?(name)
            raise ArgumentError,
                  "#{klass.name} has an argument named #{name.inspect}, which is not a valid Ruby " \
                  'name. Use snake_case letters, digits and underscores.'
          end

          replaced = replaced_method_owner(klass, name)
          return if replaced.nil?

          raise ArgumentError,
                "#{klass.name} has an argument named #{name.inspect}, which would replace " \
                "#{replaced}##{name}. Rename the argument."
        end

        # The module whose method an argument named +name+ would replace, or
        # nil when the name is free: a public Object method, or any method
        # Servus itself defines.
        def replaced_method_owner(klass, name)
          return Object if Object.public_method_defined?(name)

          defined = klass.method_defined?(name) || klass.private_method_defined?(name)
          return nil unless defined

          owner = klass.instance_method(name).owner
          return owner if owner.name&.start_with?('Servus::')

          nil
        end
      end

      # Sets one instance variable per property of the +arguments+ schema:
      # the value passed, else the property's +default+, else nil. The schema
      # has already checked the arguments, so this only assigns them.
      #
      # @param args [Hash] the arguments, by name
      # @raise [ArgumentError] for an argument the schema does not list
      def initialize(**args)
        properties = Arguments.properties(self.class)
        Arguments.refuse_unknown!(args, properties)

        properties.each do |name, property|
          value = Arguments.value_for(name, property, args)
          instance_variable_set(:"@#{name}", value)
        end
      end
    end
  end
end
