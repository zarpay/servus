# frozen_string_literal: true

module Servus
  # The guard methods every service has. Each {Servus::Guard} subclass defines
  # its +enforce_<name>!+ and +check_<name>?+ here when it is loaded.
  #
  # @example
  #   def call
  #     enforce_presence!(user: user, account: account)
  #     enforce_state!(on: account, check: :status, is: :active)
  #     success(result)
  #   end
  module Guards
    # The built-in guards. Their classes always load; their methods are
    # defined only while +config.include_default_guards+ is on.
    DEFAULTS = %w[PresenceGuard TruthyGuard FalseyGuard StateGuard].freeze

    class << self
      # Defines or removes the built-in guards' +enforce_+ and +check_+
      # methods. {Servus::Config#include_default_guards=} calls it, so the
      # setting takes effect whenever it is set, in an initializer too.
      #
      # @param enabled [Boolean]
      # @return [void]
      def apply_defaults(enabled)
        DEFAULTS.each do |name|
          guard_class = const_get(name)
          next Servus::Guard.register_guard_methods(guard_class) if enabled

          method_name = Servus::Guard.derive_method_name(guard_class)
          ["enforce_#{method_name}!", "check_#{method_name}?"].each do |method|
            remove_method(method) if method_defined?(method, false)
          end
        end
      end
    end
  end
end

require_relative 'guards/presence_guard'
require_relative 'guards/truthy_guard'
require_relative 'guards/falsey_guard'
require_relative 'guards/state_guard'

Servus::Guards.apply_defaults(Servus.config.include_default_guards)
