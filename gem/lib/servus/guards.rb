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
    class << self
      # Loads the built-in guards, unless +config.include_default_guards+ is off.
      def load_defaults
        return unless Servus.config.include_default_guards

        require_relative 'guards/presence_guard'
        require_relative 'guards/truthy_guard'
        require_relative 'guards/falsey_guard'
        require_relative 'guards/state_guard'
      end
    end
  end
end

Servus::Guards.load_defaults
