# frozen_string_literal: true

module Servus
  # A reusable precondition. Each subclass defines +enforce_<name>!+ and
  # +check_<name>?+ on every service.
  #
  # @abstract Subclass and implement {#test?}
  #
  # @example
  #   class SufficientBalanceGuard < Servus::Guard
  #     error :"treasury.insufficient_funds" do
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
    # The code a guard that declares none fails with.
    DEFAULT_CODE = :'servus.guards.failed'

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

      # Names the catalog code a failed guard fails with. Its message comes
      # from the catalog, like any failure's. The block runs on the guard
      # instance and returns the error's data, which the message interpolates.
      # Without +error+, the guard fails with +servus.guards.failed+.
      #
      # @param code [Symbol] the full code of a catalog entry
      # @yieldreturn [Hash] the error's data
      # @return [void]
      #
      # @example
      #   error :"treasury.insufficient_funds" do
      #     { required: amount, available: account.balance }
      #   end
      def error(code, &block)
        @error_code = code
        @error_data = block
      end

      # @return [Symbol] the code declared with {.error}
      def error_code
        @error_code || DEFAULT_CODE
      end

      # @return [Proc, nil] the data block declared with {.error}
      attr_reader :error_data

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

    # The error a failed guard fails with: the code the class declared, with
    # the data its block returns.
    #
    # @return [Servus::Error]
    def error
      data = instance_exec(&self.class.error_data) if self.class.error_data
      Servus::Errors.build(self.class.error_code, data: data, guard: true)
    end

    # Reads the guard's arguments by name: +amount+ for +kwargs[:amount]+.
    def method_missing(method_name, *args, &)
      kwargs.key?(method_name) ? kwargs[method_name] : super
    end

    def respond_to_missing?(method_name, include_private = false)
      kwargs.key?(method_name) || super
    end
  end
end
