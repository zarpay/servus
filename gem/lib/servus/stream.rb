# frozen_string_literal: true

require_relative 'stream/writer'

module Servus
  # The data of a service that streams: values produced one at a time, when
  # they are read. {Servus::Base#stream} builds it.
  #
  # The service's block runs each time the stream is read, so a stream that is
  # never read does no work.
  #
  # @example
  #   result = Reports::LedgerExport::Service.call(range: range)
  #   result.data.each { |row| puts row[:amount] }
  #   result.data.reason  # => nil, or the reason the stream declined with
  class Stream
    include Enumerable

    # The ways a stream's values can be checked against its +stream+ schema.
    VALIDATION_MODES = %i[first all off].freeze

    # @return [Servus::Reason, nil] what the last read declined with, nil when it reached the end
    attr_reader :reason

    class << self
      # @param mode [Object] a stream validation mode, as given
      # @return [Symbol] the mode, when it is one of {VALIDATION_MODES}
      # @raise [ArgumentError] for any other value
      # @api private
      def checked_validation_mode(mode)
        return mode if VALIDATION_MODES.include?(mode)

        raise ArgumentError, "stream validation must be one of #{VALIDATION_MODES.inspect}, not #{mode.inspect}"
      end
    end

    # @param service_class [Class] the service that streams
    # @yieldparam out [Servus::Stream::Writer]
    def initialize(service_class, &producer)
      @service_class = service_class
      @producer      = producer

      # The context of the call that returned the stream. The block runs in
      # it, however late the stream is read: after a controller action has
      # returned, say.
      @context = Context.current
    end

    # Runs the service's block, yielding each value it writes.
    #
    # @yieldparam value [Object]
    # @return [self]
    # @raise [Servus::InvalidStreamError] for a value that breaks the +stream+ schema
    def each(&consumer)
      return enum_for(:each) unless consumer

      read_in_context(&consumer)
      self
    end

    private

    def read_in_context
      reader = Context.swap(@context)

      writer = Writer.new(@service_class) do |value|
        producer = Context.swap(reader)
        yield value
      ensure
        # Enumerator#next may resume under a different reader.
        reader = Context.swap(producer)
      end

      read_into(writer)
    ensure
      Context.swap(reader)
    end

    def read_into(writer)
      Support::Instrumentation.instrument_stream(@service_class) do |payload|
        @reason = produce(writer)

        payload.merge!(written: writer.written, reason: reason)
      rescue Writer::ReaderRaised => e
        # The service's block has been left, rolling back any transaction in
        # it. The reader's exception goes on as itself, so stream.servus
        # carries it as its exception_object.
        raise e.cause
      end
    end

    # Runs the service's block. A +decline+ or a guard in it ends the stream,
    # as it would end the call. So does an exception the service declared
    # with +rescue_from+, when the declaration declines with it; a block that
    # returns +complete+ re-raises it. Any other exception is raised to the
    # reader.
    #
    # @return [Servus::Reason, nil] the reason the stream ended with
    def produce(writer)
      declined = catch(:service_declined) do
        @producer.call(writer)
        nil
      end
      return nil unless declined

      checked(declined.reason)
    rescue StandardError => e
      rescued = Support::Rescuer.response_for(@service_class, e)
      raise unless rescued&.declined?

      checked(rescued.reason)
    end

    # @raise [Servus::InvalidResultError] for a reason that breaks the catalog
    #   entry's data schema or the service's decline schema
    def checked(reason)
      Schema::Validator.validate_reason!(@service_class, reason)
      reason
    end
  end
end
