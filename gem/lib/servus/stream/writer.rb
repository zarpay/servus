# frozen_string_literal: true

module Servus
  class Stream
    # What a service writes its chunks to: the +out+ of a +stream+ block.
    class Writer
      # @return [Integer] how many chunks have been written
      attr_reader :written

      # @param service_class [Class]
      # @yieldparam chunk [Object] each chunk, as it is written
      def initialize(service_class, &consumer)
        @service_class = service_class
        @consumer = consumer
        @written = 0
      end

      # Writes one chunk to whoever is reading the stream.
      #
      # @param chunk [Object] a domain value, not serialized text
      # @return [self]
      # @raise [Servus::InvalidChunkError] for a chunk that breaks the +chunk+ schema
      def <<(chunk)
        Schema::Validator.validate_chunk!(@service_class, chunk) if validate?

        @written += 1
        @consumer.call(chunk)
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

      def validate?
        case @service_class.chunk_validation_mode || Servus.config.chunk_validation
        when :all   then true
        when :first then written.zero?
        else false
        end
      end
    end
  end
end
