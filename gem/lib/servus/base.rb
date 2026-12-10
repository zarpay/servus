# frozen_string_literal: true

module Servus
  # The class every service inherits from.
  #
  # A service declares its inputs in its +arguments+ schema, does its work in
  # +call+ and returns {#success} or {#failure}. Callers invoke it with
  # {.call}. Servus builds the service from the schema: each property becomes
  # an instance variable and a private reader (see {Support::Arguments}).
  #
  # @abstract Subclass and implement +call+
  #
  # @example
  #   class Treasury::TransferGold::Service < Servus::Base
  #     schema arguments: {
  #       type: 'object',
  #       required: %w[from to gold_dragons],
  #       properties: {
  #         from: { type: 'object' },
  #         to: { type: 'object' },
  #         gold_dragons: { type: 'integer', minimum: 1 }
  #       }
  #     }
  #
  #     def call
  #       failure(:"treasury.insufficient_funds") if from.balance < gold_dragons
  #
  #       from.withdraw!(gold_dragons)
  #       to.deposit!(gold_dragons)
  #       success(transferred: gold_dragons)
  #     end
  #   end
  #
  #   Treasury::TransferGold::Service.call(from: crown, to: watch, gold_dragons: 50)
  class Base
    include Servus::Support::Arguments
    include Servus::Support::Rescuer
    include Servus::Support::Outcomes
    include Servus::Support::Lockdown
    include Servus::Events::Emitter

    extend Servus::Schema::Declaration

    # @!method self.schema(arguments: nil, result: nil, failure: nil, stream: nil)
    #   Declares the JSON Schemas this service is validated against. A keyword
    #   left out keeps the schema declared earlier or by a superclass.
    #
    #   @param arguments [Hash] schema for the service's arguments
    #   @param result [Hash] schema for a success's data
    #   @param failure [Hash] schema for the error: its +code+, +kind+ and +data+
    #   @param stream [Hash] schema for each value of a stream
    #   @return [void]
    #   @raise [ArgumentError] on an unknown keyword or an explicit nil
    #
    #   @example
    #     schema(
    #       arguments: { type: 'object', required: ['amount'], properties: { amount: { type: 'number' } } },
    #       result: { type: 'object', required: ['transaction_id'] }
    #     )
    declare_schemas :arguments, :result, :failure, :stream

    class_attribute :stream_validation_mode, instance_accessor: false

    class << self
      # Sets the logger for this class and every service below it. +nil+
      # returns the class to the logger it inherits.
      #
      # @param logger [::Logger, nil]
      #
      # @example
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
        return superclass.logger if superclass <= Servus::Base

        Servus.logger
      end

      # Sets which values of this service's stream are checked against its
      # +stream+ schema, in place of +config.stream_validation+.
      #
      # @param mode [Symbol] +:all+, +:first+ or +:off+
      # @return [void]
      # @raise [ArgumentError] for any other value
      def stream_validation(mode)
        self.stream_validation_mode = Stream.checked_validation_mode(mode)
      end

      # Runs the service and returns its response.
      #
      # @param args [Hash] the service's arguments, as its +arguments+ schema lists them
      # @return [Servus::Response]
      # @raise [Servus::ValidationError] when arguments or the response break their schema
      # @raise [StandardError] whatever the service raises and does not rescue
      #
      # @example
      #   result = Treasury::TransferGold::Service.call(from: a, to: b, gold_dragons: 50)
      #   result.success? # => true
      #
      # @see Servus::Call the steps a call goes through
      def call(**args)
        Servus::Call.new(self, args).run
      end
    end

    # @return [::Logger] the logger of this service's class
    # @see .logger
    def logger
      self.class.logger
    end

    # @!method success(data = nil)
    #   @see Servus::Support::Outcomes#success
    # @!method failure(code, message: nil, data: nil)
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

    # Emits +on: :error!+ events and raises {Servus::Failure}.
    #
    # Use it for a broken invariant the caller cannot handle; use {#failure}
    # for a condition the domain expects. An error is an exception, not an
    # outcome: it carries a code and a message, but no data, and no schema
    # checks it. Choose a code whose catalog message needs no data, or pass
    # +message:+.
    #
    # @param code [Symbol] the full code of a catalog entry
    # @param message [String, nil] replaces the catalog's message
    # @return [void] never returns
    # @raise [Servus::Failure] carrying the failed response
    #
    # @example
    #   error!(:"ledger.unbalanced") unless ledger.balanced?
    def error!(code, message: nil)
      response = failure_response(code, message:)
      emit_events_for(:error!, response)

      raise Servus::Failure.for(response)
    end
  end
end
