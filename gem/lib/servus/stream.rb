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
  #   result.data.error   # => nil, or the error the stream failed with
  class Stream
    include Enumerable

    # @return [Servus::Error, nil] what the last read failed with, nil when it reached the end
    attr_reader :error

    # @param service_class [Class] the service that streams
    # @yieldparam out [Servus::Stream::Writer]
    def initialize(service_class, &producer)
      @service_class = service_class
      @producer      = producer
    end

    # Runs the service's block, yielding each value it writes.
    #
    # @yieldparam value [Object]
    # @return [self]
    # @raise [Servus::InvalidStreamError] for a value that breaks the +stream+ schema
    def each(&consumer)
      return enum_for(:each) unless consumer

      writer = Writer.new(@service_class, &consumer)
      raised = reader_exception_while { read_into(writer) }
      raise raised if raised

      self
    end

    private

    def read_into(writer)
      Support::Instrumentation.instrument_stream(@service_class) do |payload|
        @error = produce(writer)

        payload.merge!(written: writer.written, error: error)
      end
    end

    # Runs the block and returns the exception the reader's own block raised
    # while consuming a value, or nil. See {Writer::READER_RAISED}.
    #
    # @return [StandardError, nil]
    def reader_exception_while
      catch(Writer::READER_RAISED) do
        yield
        nil
      end
    end

    # Runs the service's block. A +failure+ or a guard in it ends the stream,
    # as it would end the call. So does an exception the service declared
    # with +rescue_from+. Any other exception is raised to the reader.
    #
    # @return [Servus::Error, nil] the error the stream ended with
    def produce(writer)
      failed = catch(:service_failure) do
        @producer.call(writer)
        nil
      end
      return nil unless failed

      checked(failed.error)
    rescue StandardError => e
      rescued = Support::Rescuer.response_for(@service_class, e)
      raise unless rescued&.failure?

      checked(rescued.error)
    end

    # @raise [Servus::InvalidResultError] for an error that breaks the catalog
    #   entry's data schema or the service's failure schema
    def checked(error)
      Schema::Validator.validate_error!(@service_class, error)
      error
    end
  end
end
