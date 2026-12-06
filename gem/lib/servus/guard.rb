# frozen_string_literal: true

module Servus
  # Base class for guards that encapsulate validation logic with rich error responses.
  #
  # Guard classes define reusable validation rules with declarative metadata and
  # localized error messages. They provide a clean, performant alternative to
  # scattering validation logic throughout services.
  #
  # @example Basic guard
  #   class SufficientBalanceGuard < Servus::Guard
  #     error :'treasury.insufficient_funds'
  #
  #     message "Insufficient balance: need %{required}, have %{available}" do
  #       {
  #         required: amount,
  #         available: account.balance
  #       }
  #     end
  #
  #     def test?
  #       account.balance >= amount
  #     end
  #   end
  #
  # @example Using a guard in a service
  #   class TransferService < Servus::Base
  #     def call
  #       enforce_sufficient_balance!(account: from_account, amount: amount)
  #       # ... perform transfer ...
  #       success(result)
  #     end
  #   end
  #
  # @see Servus::Guards
  # @see Servus::Base
  class Guard
    class << self
      # Executes a guard and throws :service_failure with a failed response if validation fails.
      #
      # This is the bang (!) execution method that halts execution on failure.
      # The caller is responsible for catching the thrown error and handling it.
      #
      # @param guard_class [Class] the guard class to execute
      # @param kwargs [Hash] keyword arguments for the guard
      # @return [void] returns nil if guard passes
      # @throw [:service_failure, Servus::Response] a failed response, if the guard fails
      #
      # @example
      #   Servus::Guard.execute!(EnsurePositive, amount: 100)  # passes, returns nil
      #   Servus::Guard.execute!(EnsurePositive, amount: -10) # throws :service_failure
      def execute!(guard_class, **)
        guard = guard_class.new(**)
        return if guard.test?

        throw(:service_failure, Servus::Response.new(error: guard.error))
      end

      # Executes a guard and returns boolean result without throwing.
      #
      # This is the predicate (?) execution method for conditional checks.
      #
      # @param guard_class [Class] the guard class to execute
      # @param kwargs [Hash] keyword arguments for the guard
      # @return [Boolean] true if guard passes, false otherwise
      #
      # @example
      #   Servus::Guard.execute?(EnsurePositive, amount: 100) # => true
      #   Servus::Guard.execute?(EnsurePositive, amount: -10) # => false
      def execute?(guard_class, **)
        guard_class.new(**).test?
      end

      # Names the catalog code a failed guard fails with. A short code is
      # looked up from the guard's namespace outwards.
      #
      # Without one, the guard fails with the kind +:unprocessable+, which a
      # strict catalog refuses.
      #
      # @param code [Symbol]
      # @return [void]
      #
      # @example
      #   class SufficientBalanceGuard < Servus::Guard
      #     error :"treasury.insufficient_funds"
      #   end
      def error(code)
        @error_code = code
      end

      # @return [Symbol, nil] the code declared with {.error}
      attr_reader :error_code

      # Declares the message template and data block.
      #
      # The template can be a String (static or with %{} interpolation),
      # a Symbol (I18n key), a Proc (dynamic), or a Hash (inline translations).
      #
      # The block provides data for message interpolation and is evaluated
      # in the guard instance's context.
      #
      # @param template [String, Symbol, Proc, Hash] the message template
      # @yield block that returns a Hash of interpolation data
      # @return [void]
      #
      # @example With string template
      #   message "Balance must be at least %{minimum}" do
      #     { minimum: 100 }
      #   end
      #
      # @example With I18n key
      #   message :insufficient_balance do
      #     { required: amount, available: account.balance }
      #   end
      def message(template, &block)
        @message_template = template
        @message_block    = block if block_given?
      end

      # Returns the message template.
      #
      # @return [String, Symbol, Proc, Hash, nil] the message template
      attr_reader :message_template

      # Returns the message data block.
      #
      # @return [Proc, nil] the message data block
      attr_reader :message_block

      # Hook called when a class inherits from Guard.
      #
      # Automatically defines guard methods on the Servus::Guards module.
      #
      # @param subclass [Class] the inheriting class
      # @return [void]
      # @api private
      def inherited(subclass)
        super
        register_guard_methods(subclass)
      end

      # Defines bang and predicate methods on Servus::Guards for the guard class.
      #
      # Creates two methods:
      #   - enforce_<name>! (throws :service_failure on validation failure)
      #   - check_<name>? (returns boolean)
      #
      # @param guard_class [Class] the guard class to register
      # @return [void]
      # @api private
      #
      # @example
      #   # For SufficientBalanceGuard, creates:
      #   #   enforce_sufficient_balance!(account:, amount:)
      #   #   check_sufficient_balance?(account:, amount:)
      def register_guard_methods(guard_class)
        return unless guard_class.name

        base_name = derive_method_name(guard_class)

        # Define bang method (throws on failure)
        Servus::Guards.define_method("enforce_#{base_name}!") do |**kwargs|
          Servus::Guard.execute!(guard_class, **kwargs)
        end

        # Define predicate method (returns boolean)
        Servus::Guards.define_method("check_#{base_name}?") do |**kwargs|
          Servus::Guard.execute?(guard_class, **kwargs)
        end
      end

      # Converts a guard class name to a method name.
      #
      # Strips the 'Guard' suffix and converts to snake_case.
      # The resulting name is used with 'enforce_' and 'check_' prefixes.
      #
      # @param guard_class [Class] the guard class
      # @return [String] the base method name (without enforce_/check_ prefix or ! or ?)
      # @api private
      #
      # @example
      #   derive_method_name(SufficientBalanceGuard) # => "sufficient_balance"
      #   derive_method_name(PresenceGuard) # => "presence"
      def derive_method_name(guard_class)
        class_name = guard_class.name.split('::').last
        class_name.gsub(/Guard$/, '')
                  .gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2')
                  .gsub(/([a-z\d])([A-Z])/, '\1_\2')
                  .downcase
      end
    end

    attr_reader :kwargs

    # Initializes a new guard instance with the provided arguments.
    #
    # @param kwargs [Hash] keyword arguments for the guard
    def initialize(**kwargs)
      @kwargs = kwargs
    end

    # Tests whether the guard passes.
    #
    # Subclasses must implement this zero-argument method. Arguments passed
    # to `new` are stored as `@kwargs` and exposed via `method_missing`, so
    # `test?` reads them directly off the instance.
    #
    # @return [Boolean] true if the guard passes, false otherwise
    # @raise [NotImplementedError] if not implemented by subclass
    #
    # @example
    #   def test?
    #     account.balance >= amount
    #   end
    def test?
      raise NotImplementedError, "#{self.class} must implement #test?"
    end

    # Returns the formatted error message.
    #
    # Uses {Servus::Support::MessageResolver} to resolve the template and
    # interpolate data from the message block.
    #
    # @return [String] the formatted error message
    # @see Servus::Support::MessageResolver
    def message
      Servus::Support::MessageResolver.new(
        template: self.class.message_template,
        data: self.class.message_block ? instance_exec(&self.class.message_block) : {},
        i18n_scope: 'guards'
      ).resolve(context: self)
    end

    # The error a failed guard fails with: the code the class declared, with
    # the guard's own message when it has one.
    #
    # @return [Servus::Error]
    def error
      Servus::Errors.build(error_name, message: declared_message, from: self.class, guard: true)
    end

    # Provides convenience access to kwargs as methods.
    #
    # This allows the message data block to access parameters directly
    # (e.g., `amount` instead of `kwargs[:amount]`).
    #
    # @param method_name [Symbol] the method name
    # @param args [Array] method arguments
    # @param block [Proc] method block
    # @return [Object] the value from kwargs
    # @raise [NoMethodError] if the method is not found
    # @api private
    def method_missing(method_name, *args, &)
      kwargs[method_name] || super
    end

    # Checks if the guard responds to a method.
    #
    # @param method_name [Symbol] the method name
    # @param include_private [Boolean] whether to include private methods
    # @return [Boolean] true if the method exists or is in kwargs
    # @api private
    def respond_to_missing?(method_name, include_private = false)
      kwargs.key?(method_name) || super
    end

    private

    # The code the class declared. A guard that declared none fails as unprocessable.
    def error_name
      self.class.error_code || :unprocessable
    end

    # The guard's own message. A guard that declared none leaves it to the catalog.
    def declared_message
      message if self.class.message_template
    end
  end
end
