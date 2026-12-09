# frozen_string_literal: true

module Servus
  class Stream
    # What a service writes its values to: the +out+ of a +stream+ block.
    class Writer
      # Thrown with an exception the reader raised, so that it leaves the
      # service's block without being taken for one of the service's own.
      READER_RAISED = :stream_reader_raised

      # @return [Integer] how many values have been written
      attr_reader :written

      # @param service_class [Class]
      # @yieldparam value [Object] each value, as it is written
      def initialize(service_class, &consumer)
        @service_class = service_class
        @consumer = consumer
        @written = 0
      end

      # Writes one value to whoever is reading the stream.
      #
      # @param value [Object] a domain value, not serialized text
      # @return [self]
      # @raise [Servus::InvalidStreamError] for a checked value that breaks the +stream+ schema
      def <<(value)
        Schema::Validator.validate_stream!(@service_class, value) if validate?

        @written += 1
        deliver(value)
        self
      end

      # Ends the stream with a failure, as {Servus::Base#failure!} ends a call.
      #
      # @param code [Symbol, nil] a catalog code, or a kind
      # @param options [Hash] +kind+, +message+ and +data+, as +failure+ takes them
      # @raise [Servus::InvalidResultError] for data that breaks the catalog entry's schema
      def fail!(code = nil, **)
        error = Errors.build(code, from: @service_class, **)
        Schema::Validator.validate_error!(@service_class, error)

        throw FAILURE, error
      end

      private

      def deliver(value)
        @consumer.call(value)
      rescue StandardError => e
        throw READER_RAISED, e
      end

      def validate?
        case @service_class.stream_validation_mode || Servus.config.stream_validation
        when :all   then true
        when :first then written.zero?
        else false
        end
      end
    end
  end
end
