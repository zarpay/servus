# frozen_string_literal: true

module Servus
  class Stream
    # What a service writes its values to: the +out+ of a +stream+ block.
    class Writer
      # Carries an exception the reader raised out of the service's block.
      #
      # It is not a StandardError, so the service's own +rescue+ and
      # +rescue_from+ never take it for one of theirs. It is an exception,
      # not a +throw+, so a transaction the block is inside rolls back.
      # {Servus::Stream#each} raises the reader's exception again, as itself.
      #
      # @api private
      class ReaderRaised < Exception # rubocop:disable Lint/InheritException
      end

      # @return [Integer] how many values have been written
      attr_reader :written

      # @param service_class [Class]
      # @yieldparam value [Object] each value, as it is written
      def initialize(service_class, &consumer)
        @service_class = service_class
        @consumer      = consumer
        @written       = 0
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

      private

      def deliver(value)
        @consumer.call(value)
      rescue StandardError
        # Raised from inside the rescue, so the reader's exception is its cause.
        raise ReaderRaised
      end

      def validate?
        case @service_class.stream_validation_mode || Servus.config.stream_validation
        when :all   then true
        when :first then written.zero?
        when :off   then false
        end
      end
    end
  end
end
