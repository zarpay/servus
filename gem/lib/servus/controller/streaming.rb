# frozen_string_literal: true

module Servus
  module Controller
    # Sends a {Servus::Stream} to the client as it is produced.
    #
    # @example
    #   call_service Reports::LedgerExport::Service, report_params do |on|
    #     on.success { |stream| stream_body stream, filename: 'ledger.ndjson' }
    #   end
    module Streaming
      # Writes each value of a stream as one line of JSON.
      JSON_LINE = ->(value) { "#{value.to_json}\n" }

      # The content type of a body of JSON lines.
      NDJSON = 'application/x-ndjson'

      # Sends a stream as the response body, one value at a time. Each value
      # is a line of JSON, unless a block says how to write it.
      #
      # A stream that fails part-way ends the body there: a raw body has no
      # way to say more. The failure is logged.
      #
      # @param stream [Servus::Stream]
      # @param content_type [String] the body's content type
      # @param filename [String, nil] has the browser download the body under this name
      # @yieldparam value [Object] one value of the stream
      # @yieldreturn [String] the text to send for it
      # @return [void]
      #
      # @example Tab-separated text
      #   stream_body(stream, content_type: 'text/plain') { |row| "#{row[:id]}\t#{row[:amount]}\n" }
      def stream_body(stream, content_type: NDJSON, filename: nil, &serializer)
        serializer ||= JSON_LINE

        set_stream_headers(content_type: content_type, filename: filename)
        self.response_body = stream.lazy.map { |value| serializer.call(value) }
      end

      # Sends a stream as server-sent events, one event per value. The
      # controller must include +ActionController::Live+.
      #
      # A stream that fails part-way sends a last event named +error+, whose
      # data is the error's +to_h+.
      #
      # @param stream [Servus::Stream]
      # @param event [String, nil] the name given to each value's event
      # @return [void]
      def stream_sse(stream, event: nil)
        response.headers['Content-Type'] = 'text/event-stream'
        sse = ActionController::Live::SSE.new(response.stream, event: event)

        stream.each { |value| sse.write(value) }
        sse.write(stream.error.to_h, event: 'error') if stream.failed?
      ensure
        sse&.close
      end

      private

      def set_stream_headers(content_type:, filename:)
        response.content_type = content_type
        response.headers['Content-Disposition'] = attachment_named(filename) if filename
        response.headers['Last-Modified'] = Time.now.httpdate # stops Rack::ETag buffering the body
      end

      def attachment_named(filename)
        ActionDispatch::Http::ContentDisposition.format(disposition: 'attachment', filename: filename)
      end
    end
  end
end
