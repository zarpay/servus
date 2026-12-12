# frozen_string_literal: true

module Servus
  module Extensions
    module Lazily
      # Adds +lazily+ to {Servus::Base}: a service input that is either a record
      # or the value to find it by. {Lazily.install!} extends Servus::Base with
      # it once ActiveRecord loads.
      module Call
        # Defines a reader that resolves the input to a record on first access
        # and memoizes it. A record is returned as it is, an array is resolved
        # with +.where+, and any other value with +.find+ or +.find_by!+.
        #
        # @param name [Symbol] the instance variable and reader name
        # @param finds [Class] the model class to look the record up in
        # @param by [Symbol] the lookup column
        # @param optional [Boolean] resolve to +nil+ in place of raising when the
        #   value is nil or finds no record
        # @return [void]
        #
        # @example
        #   lazily :account, finds: Account, by: :uuid
        #   # account: "abc-def" => Account.find_by!(uuid: "abc-def")
        #   # account: account   => account
        def lazily(name, finds:, by: :id, optional: false)
          @lazy_resolvers ||= {}

          @lazy_resolvers[name] = {
            klass: finds,
            by: by,
            optional: optional
          }

          define_resolver_method(name, finds, by, optional)
        end

        # The resolvers declared on this service and the services it inherits
        # from. A subclass's own declaration of a name wins.
        #
        # @return [Hash{Symbol => Hash}] the declared resolvers, by name
        def lazy_resolvers
          inherited = {}
          inherited = superclass.lazy_resolvers if superclass.respond_to?(:lazy_resolvers)

          inherited.merge(@lazy_resolvers || {})
        end

        private

        # The reader lives on a prepended module, so it wraps any +attr_reader+
        # the service declares. The service keeps one such module for all its
        # +lazily+ readers.
        def define_resolver_method(name, klass, by, optional)
          @_resolver_module ||= Module.new
          prepend(@_resolver_module) unless ancestors.include?(@_resolver_module)

          variable = :"@#{name}"

          @_resolver_module.define_method(name) do
            # Remembers which inputs were resolved, as a resolved value can be nil.
            @_lazily_resolved ||= {}
            return instance_variable_get(variable) if @_lazily_resolved[name]

            resolved = Resolver.call(
              instance_variable_get(variable),
              klass: klass,
              by: by,
              name: name,
              optional: optional
            )
            @_lazily_resolved[name] = true
            instance_variable_set(variable, resolved)
          end
        end
      end
    end
  end
end
