# frozen_string_literal: true

module Servus
  module Support
    # Makes {Servus::Base.call} the only way to run a service: +.new+ and
    # the instance +#call+ are private, so nothing skips validation, logging,
    # guards and events.
    module Lockdown
      class << self
        # @api private
        # @param base [Class] the class to lock down: {Servus::Base}
        # @return [void]
        def included(base)
          base.singleton_class.send(:private, :new)
          base.singleton_class.prepend(Inherited)
        end
      end

      # Gives every subclass the {PrivateCall} hook.
      module Inherited
        # @param subclass [Class]
        # @return [void]
        def inherited(subclass)
          super
          subclass.extend(PrivateCall)
        end
      end

      # Makes an instance +#call+ private as soon as it is defined.
      module PrivateCall
        # @param name [Symbol] the method just defined
        # @return [void]
        def method_added(name)
          super
          private :call if name == :call && public_method_defined?(:call)
        end
      end
    end
  end
end
