# frozen_string_literal: true

module Servus
  module Controller
    # Turn the chunks of a stream into the text of a response body.
    #
    # @api private
    module Serializers
      # One JSON document per line.
      NDJSON = ->(chunk) { "#{chunk.to_json}\n" }

      # One row per chunk, under a header row of the first chunk's keys.
      # Needs the +csv+ gem, which Ruby no longer loads by default.
      class CSV
        def initialize
          require 'csv'

          @header_written = false
        end

        # @param chunk [Hash]
        # @return [String] the chunk's row, after the header row for the first chunk
        def call(chunk)
          return row(chunk.values) if @header_written

          @header_written = true
          row(chunk.keys) + row(chunk.values)
        end

        private

        def row(values)
          ::CSV.generate_line(values)
        end
      end

      # @param format [Symbol] +:ndjson+ or +:csv+
      # @return [#call] a serializer of its own for one stream
      def self.for(format)
        case format
        when :ndjson then NDJSON
        when :csv    then CSV.new
        end
      end
    end
  end
end
