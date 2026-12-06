# frozen_string_literal: true

require_relative 'serializers'

module Servus
  module Controller
    # Sends a {Servus::Stream} to the client as it is produced.
    #
    # @example
    #   call_service Reports::LedgerExport::Service, report_params do |on|
    #     on.success { |stream| stream_body stream, as: :csv, filename: 'ledger.csv' }
    #   end
    module Streaming
      # Sends a stream as the response body, one serialized chunk at a time.
      #
      # A stream that fails part-way ends the body there: a raw body has no
      # way to say more. The failure is logged.
      #
      # @param stream [Servus::Stream]
      # @param as [Symbol] +:ndjson+ or +:csv+; with a block, the body's content type
      # @param filename [String, nil] has the browser download the body under this name
      # @yieldparam chunk [Object] serializes one chunk, in place of +as+
      # @yieldreturn [String]
      # @return [void]
      def stream_body(stream, as: :ndjson, filename: nil, &serializer)
        serializer ||= Serializers.for(as)

        set_stream_headers(content_type: Mime[as], filename: filename)
        self.response_body = stream.lazy.map { |chunk| serializer.call(chunk) }
      end

      # Sends a stream as server-sent events, one event per chunk. The
      # controller must include +ActionController::Live+.
      #
      # A stream that fails part-way sends a last event named +error+, whose
      # data is the error's +to_h+.
      #
      # @param stream [Servus::Stream]
      # @param event [String, nil] the name given to each chunk's event
      # @return [void]
      def stream_sse(stream, event: nil)
        response.headers['Content-Type'] = 'text/event-stream'
        sse = ActionController::Live::SSE.new(response.stream, event: event)

        stream.each { |chunk| sse.write(chunk) }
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
