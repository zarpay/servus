# frozen_string_literal: true

module Servus
  module Support
    # Makes {Servus::Base.call} the only way to run a service: +.new+ and
    # the instance +#call+ are private, so nothing skips validation, logging,
    # guards and events. Turn it off with +config.lockdown_enabled = false+.
    module Lockdown
      def self.included(base)
        base.extend(ClassMethods)
        base.singleton_class.prepend(Inherited)
        base.apply_lockdown!
      end

      # Gives every subclass the {PrivateCall} hook.
      module Inherited
        def inherited(subclass)
          super
          subclass.extend(PrivateCall)
        end
      end

      # Makes an instance +#call+ private as soon as it is defined.
      module PrivateCall
        def method_added(name)
          super
          return unless Servus.config.lockdown_enabled

          private :call if name == :call && public_method_defined?(:call)
        end
      end

      # Class methods for {Servus::Base}.
      module ClassMethods
        # Makes +.new+ private or public, as +config.lockdown_enabled+ says.
        def apply_lockdown!
          if Servus.config.lockdown_enabled
            singleton_class.send(:private, :new)
          else
            singleton_class.send(:public, :new)
          end
        end
      end
    end
  end
end
