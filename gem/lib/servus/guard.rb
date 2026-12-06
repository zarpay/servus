# frozen_string_literal: true

module Servus
  # A reusable precondition. Each subclass defines +enforce_<name>!+ and
  # +check_<name>?+ on every service.
  #
  # @abstract Subclass and implement {#test?}
  #
  # @example
  #   class SufficientBalanceGuard < Servus::Guard
  #     error :'treasury.insufficient_funds'
  #
  #     message 'Insufficient balance: need %{required}, have %{available}' do
  #       { required: amount, available: account.balance }
  #     end
  #
  #     def test?
  #       account.balance >= amount
  #     end
  #   end
  #
  #   enforce_sufficient_balance!(account: from_account, amount: amount)
  class Guard
    class << self
      # Runs a guard and ends the service with a failure if it does not pass.
      #
      # @param guard_class [Class] the guard to run
      # @param kwargs [Hash] the guard's arguments
      # @return [nil] when the guard passes
      # @throw [:service_failure, Servus::Response] when it does not
      def execute!(guard_class, **)
        guard = guard_class.new(**)
        return if guard.test?

        throw(:service_failure, Servus::Response.new(error: guard.error))
      end

      # Runs a guard and says whether it passes.
      #
      # @param guard_class [Class] the guard to run
      # @param kwargs [Hash] the guard's arguments
      # @return [Boolean]
      def execute?(guard_class, **)
        guard_class.new(**).test?
      end

      # Names the catalog code a failed guard fails with. A short code is
      # looked up from the guard's namespace outwards. Without one, the guard
      # fails with the kind +:unprocessable+.
      #
      # @param code [Symbol]
      # @return [void]
      def error(code)
        @error_code = code
      end

      # @return [Symbol, nil] the code declared with {.error}
      attr_reader :error_code

      # Declares the guard's message. The block returns the data the template
      # interpolates and runs on the guard instance.
      #
      # @param template [String, Symbol, Proc, Hash] a string, an I18n key, a
      #   callable, or one string per locale
      # @yieldreturn [Hash] interpolation data
      # @return [void]
      #
      # @example
      #   message 'Balance must be at least %{minimum}' do
      #     { minimum: 100 }
      #   end
      def message(template, &block)
        @message_template = template
        @message_block    = block if block_given?
      end

      # @return [String, Symbol, Proc, Hash, nil] the template declared with {.message}
      attr_reader :message_template

      # @return [Proc, nil] the data block declared with {.message}
      attr_reader :message_block

      def inherited(subclass)
        super
        register_guard_methods(subclass)
      end

      # Defines +enforce_<name>!+ and +check_<name>?+ on {Servus::Guards}.
      def register_guard_methods(guard_class)
        return unless guard_class.name

        base_name = derive_method_name(guard_class)

        Servus::Guards.define_method("enforce_#{base_name}!") do |**kwargs|
          Servus::Guard.execute!(guard_class, **kwargs)
        end

        Servus::Guards.define_method("check_#{base_name}?") do |**kwargs|
          Servus::Guard.execute?(guard_class, **kwargs)
        end
      end

      # @example
      #   derive_method_name(SufficientBalanceGuard) # => "sufficient_balance"
      def derive_method_name(guard_class)
        class_name = guard_class.name.split('::').last
        class_name.gsub(/Guard$/, '')
                  .gsub(/([A-Z]+)([A-Z][a-z])/, '\1_\2')
                  .gsub(/([a-z\d])([A-Z])/, '\1_\2')
                  .downcase
      end
    end

    # @return [Hash] the arguments the guard was given
    attr_reader :kwargs

    # @param kwargs [Hash] the guard's arguments, readable by name in {#test?}
    def initialize(**kwargs)
      @kwargs = kwargs
    end

    # Whether the guard passes.
    #
    # @return [Boolean]
    # @raise [NotImplementedError] unless the subclass implements it
    #
    # @example
    #   def test?
    #     account.balance >= amount
    #   end
    def test?
      raise NotImplementedError, "#{self.class} must implement #test?"
    end

    # @return [String] the declared message, with its data interpolated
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

    # Reads the guard's arguments by name: +amount+ for +kwargs[:amount]+.
    def method_missing(method_name, *args, &)
      kwargs[method_name] || super
    end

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
