# frozen_string_literal: true

module Servus
  # A reusable precondition: a small class that says whether something holds,
  # and declines with a catalogued code when it does not.
  #
  # A guard declares its arguments in an +arguments+ schema, as a service
  # does, and implements {#verify}. Each property becomes an instance variable
  # and a private reader. +verify+ returns when the guard passes and calls
  # {#decline} when it does not; +decline+ ends the guard from +verify+ or any
  # method it calls.
  #
  # Callers use the class methods: {.enforce!} ends the running service with
  # the guard's decline, from +call+ or any method the service calls, and
  # {.passes?} answers true or false anywhere.
  #
  # @abstract Subclass and implement {#verify}
  #
  # @example
  #   class SufficientBalanceGuard < Servus::Guard
  #     schema arguments: {
  #       type: 'object',
  #       required: %w[account amount],
  #       properties: {
  #         account: { type: 'object' },
  #         amount: { type: 'integer' }
  #       }
  #     }
  #
  #     def verify
  #       return if account.balance >= amount
  #
  #       decline(:"treasury.insufficient_funds",
  #               data: { required: amount, available: account.balance })
  #     end
  #   end
  #
  #   SufficientBalanceGuard.enforce!(account: from_account, amount: amount)
  #   SufficientBalanceGuard.passes?(account: from_account, amount: amount)
  class Guard
    include Servus::Support::Arguments

    extend Servus::Schema::Declaration

    DECLINED = :servus_guard_declined
    private_constant :DECLINED

    # @!method self.schema(arguments: nil)
    #   Declares the JSON Schema the guard's arguments are checked against,
    #   and built from.
    #
    #   @param arguments [Hash] schema for the guard's arguments
    #   @return [void]
    declare_schemas :arguments

    class << self
      # Ends the running service with the guard's decline when it does not
      # pass. Outside a service, where there is nothing to end, it raises
      # {Servus::Error} instead, as +error!+ does.
      #
      # @param args [Hash] the guard's arguments
      # @return [nil] when the guard passes
      # @throw [:service_declined, Servus::Response] when it does not, inside a service
      # @raise [Servus::Error] when it does not, outside a service
      # @raise [Servus::InvalidArgumentsError] when the arguments break the schema
      def enforce!(**)
        response = run(**)
        return if response.nil?

        begin
          throw(:service_declined, response)
        rescue UncaughtThrowError => e
          raise unless e.tag == :service_declined

          raise Servus::Error.for(response)
        end
      end

      # Whether the guard passes.
      #
      # @param args [Hash] the guard's arguments
      # @return [Boolean]
      # @raise [Servus::InvalidArgumentsError] when the arguments break the schema
      def passes?(**)
        run(**).nil?
      end

      private

      # A guard is only run through enforce! and passes?, which check its
      # arguments first.
      private :new

      # @return [Servus::Response, nil] the decline, or nil when the guard passes
      def run(**args)
        Servus::Schema::Validator.validate_arguments!(self, args)
        guard = Servus::Support::Arguments.build(self, args)

        catch(DECLINED) do
          guard.verify
          nil
        end
      end
    end

    # Says whether the guard passes: returns when it does, and calls
    # {#decline} when it does not.
    #
    # @return [void]
    # @raise [NotImplementedError] unless the subclass implements it
    def verify
      raise NotImplementedError, "#{self.class} must implement #verify"
    end

    private

    # Ends the guard with a decline. It takes what a service's +decline+
    # takes: the full code of a catalog entry, with an optional message and
    # data, which the entry's data schema checks when the service's response
    # is validated.
    #
    # @param code [Symbol] the full code of a catalog entry
    # @param message [String, nil] replaces the catalog's message
    # @param data [Hash, nil] the reason's data
    # @return [void] never returns
    # @raise [Servus::Codes::UnknownCodeError] for a code the catalog does not have
    def decline(code, message: nil, data: nil)
      reason = Servus::Codes.build(code, message: message, data: data)
      throw(DECLINED, Servus::Response.new(reason: reason))
    end
  end
end
