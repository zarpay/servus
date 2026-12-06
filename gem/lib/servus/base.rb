# frozen_string_literal: true

module Servus
  # The class every service inherits from.
  #
  # A service takes its inputs in +initialize+, does its work in +call+ and
  # returns {#success} or {#failure}. Callers invoke it with {.call}.
  #
  # @abstract Subclass and implement +initialize+ and +call+
  #
  # @example
  #   class Treasury::TransferGold::Service < Servus::Base
  #     def initialize(from:, to:, gold_dragons:)
  #       @from, @to, @gold_dragons = from, to, gold_dragons
  #     end
  #
  #     def call
  #       return failure('Insufficient funds') if @from.balance < @gold_dragons
  #
  #       @from.withdraw!(@gold_dragons)
  #       @to.deposit!(@gold_dragons)
  #       success(transferred: @gold_dragons)
  #     end
  #   end
  #
  #   Treasury::TransferGold::Service.call(from: crown, to: watch, gold_dragons: 50)
  class Base
    include Servus::Support::Rescuer
    include Servus::Support::Outcomes
    include Servus::Support::Lockdown
    include Servus::Events::Emitter
    include Servus::Guards

    extend Servus::Schema::Declaration

    # @!method self.schema(arguments: nil, result: nil, failure: nil)
    #   Declares the JSON schemas used to validate this service.
    #
    #   Arguments are validated before +call+ runs, so the body can trust the
    #   shape of its inputs. Result data is validated after it returns, so a
    #   service that stops honouring its own contract fails loudly rather than
    #   shipping the wrong shape to its callers.
    #
    #   Schemas may reference shared fragments registered with
    #   {Servus::Schema.register}; refs are resolved on first read.
    #
    #   Omitting a keyword leaves any schema declared earlier — or by a
    #   superclass — in place. Passing one explicitly as +nil+ raises.
    #
    #   @param arguments [Hash] JSON schema for the service's arguments
    #   @param result [Hash] JSON schema for successful result data
    #   @param failure [Hash] JSON schema for failure response data
    #   @return [void]
    #   @raise [ArgumentError] on an unknown keyword or an explicit nil
    #
    #   @example Declaring arguments and result schemas
    #     class ProcessPayment::Service < Servus::Base
    #       schema(
    #         arguments: {
    #           type: 'object',
    #           required: ['user_id', 'amount'],
    #           properties: {
    #             user_id: { type: 'integer' },
    #             amount: { type: 'number', minimum: 0.01 }
    #           }
    #         },
    #         result: {
    #           type: 'object',
    #           required: ['transaction_id'],
    #           properties: { transaction_id: { type: 'string' } }
    #         }
    #       )
    #     end
    #
    #   @example Referencing a shared fragment
    #     schema arguments: {
    #       type: 'object',
    #       properties: { amount: { '$ref' => '#/core/$defs/amount' } }
    #     }
    #
    #   @see Servus::Schema
    #
    # @!method self.arguments_schema
    #   @return [Hash, nil] the compiled arguments schema
    # @!method self.result_schema
    #   @return [Hash, nil] the compiled result schema
    # @!method self.failure_schema
    #   @return [Hash, nil] the compiled failure schema
    # @!method self.stream_schema
    #   @return [Hash, nil] the compiled schema for each value of a stream
    declare_schemas :arguments, :result, :failure, :stream

    class_attribute :stream_validation_mode, instance_accessor: false

    # Support class aliases
    Logger = Servus::Support::Logger
    Emitter = Servus::Events::Emitter
    Validator = Servus::Schema::Validator

    class << self
      # Assigns the logger Servus writes this service's call, outcome, and
      # error lines through. It covers this class and every service below it.
      #
      # Build the logger from {Servus.logger} so it keeps the appenders and
      # formatting the app configured, rather than replacing them.
      #
      # Assigning +nil+ returns the class to the logger it inherits.
      #
      # @param logger [::Logger, nil]
      #
      # @example Giving an engine's services their own logger
      #   class Treasury::ApplicationService < Servus::Base
      #     self.logger = SemanticLogger[Treasury]
      #   end
      attr_writer :logger

      # The logger for this service class: its own, else the one it inherits,
      # else {Servus.logger}.
      #
      # @return [::Logger]
      def logger
        return @logger if @logger

        superclass <= Servus::Base ? superclass.logger : Servus.logger
      end

      # Sets which values of this service's stream are checked against its
      # +stream+ schema, in place of +config.stream_validation+.
      #
      # @param mode [Symbol] +:all+, +:first+ or +:off+
      # @return [void]
      def stream_validation(mode)
        self.stream_validation_mode = mode
      end
    end

    # @return [::Logger] the logger of this service's class
    # @see .logger
    def logger
      self.class.logger
    end

    # @!method success(data = nil)
    #   @see Servus::Support::Outcomes#success
    # @!method failure(code = nil, kind: nil, message: nil, data: nil)
    #   @see Servus::Support::Outcomes#failure

    # A successful response whose data is a {Servus::Stream}. The block runs
    # when the stream is read, after +call+ has returned.
    #
    # @yieldparam out [Servus::Stream::Writer] write values with +out << value+
    # @return [Servus::Response]
    #
    # @example
    #   def call
    #     stream do |out|
    #       Ledger.find_each { |row| out << row.slice(:id, :amount) }
    #     end
    #   end
    def stream(&)
      success(Stream.new(self.class, &))
    end

    # Ends the service with a failure response, from anywhere +call+ reaches.
    #
    # Takes the same arguments as {#failure} and the caller cannot tell the
    # two apart. It is a +throw+, not an exception: +rescue+ does not see it
    # and +ensure+ still runs.
    #
    # @return [void] never returns
    #
    # @example
    #   def account_open!
    #     failure!(:account_closed) unless account.open?
    #   end
    #
    # @note Leaving an ActiveRecord +transaction+ or +with_lock+ block this way
    #   commits it, as any non-exception exit does.
    def failure!(...)
      throw :service_failure, failure(...)
    end

    # Emits +on: :error!+ events and raises {Servus::Failure}.
    #
    # Takes the same arguments as {#failure}. Use it for a broken invariant
    # the caller cannot handle; use {#failure} for a condition the domain expects.
    #
    # @return [void] never returns
    # @raise [Servus::Failure] carrying the failed response
    #
    # @example
    #   error!(:ledger_unbalanced) unless ledger.balanced?
    def error!(...)
      response = failure(...)
      emit_events_for(:error!, response)

      raise Servus::Failure.for(response)
    end

    # Runs the service and returns its response.
    #
    # @param args [Hash] the keyword arguments for the service's +initialize+
    # @return [Servus::Response]
    # @raise [Servus::ValidationError] when arguments or the response break their schema
    # @raise [StandardError] whatever the service raises and does not rescue
    #
    # @example
    #   result = Treasury::TransferGold::Service.call(from: a, to: b, gold_dragons: 50)
    #   result.success? # => true
    #
    # @see Servus::Call the steps a call goes through
    def self.call(**args)
      Servus::Call.new(self, args).run
    end
  end
end
