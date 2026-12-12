# frozen_string_literal: true

module Servus
  module Controller
    # Sends a {Servus::Stream} to the client as it is produced.
    #
    # @example
    #   call_service Reports::LedgerExport::Service, report_params do |on|
    #     on.complete do |stream|
    #       stream_body(stream, content_type: 'application/x-ndjson') { |row| "#{row.to_json}\n" }
    #     end
    #   end
    module Streaming
      # Sends a stream as the response body, one value at a time. The block
      # turns each value into the text sent for it.
      #
      # A stream that declines part-way ends the body there: a raw body has no
      # way to say more. The decline is logged.
      #
      # @param stream [Servus::Stream]
      # @param content_type [String] the body's content type
      # @yieldparam value [Object] one value of the stream
      # @yieldreturn [String] the text to send for it
      # @return [void]
      def stream_body(stream, content_type:, &serializer)
        response.content_type             = content_type
        response.headers['Last-Modified'] = Time.now.httpdate # stops Rack::ETag buffering the body

        self.response_body = stream.lazy.map(&serializer)
      end

      # Sends a stream as server-sent events, one event per value. The
      # controller must include +ActionController::Live+.
      #
      # A stream that declines part-way sends a last event named +decline+,
      # whose data is the reason's +to_h+.
      #
      # @param stream [Servus::Stream]
      # @param event [String, nil] the name given to each value's event
      # @return [void]
      def stream_sse(stream, event: nil)
        response.headers['Content-Type'] = 'text/event-stream'
        sse                              = ActionController::Live::SSE.new(response.stream, event: event)

        stream.each { |value| sse.write(value) }
        sse.write(stream.reason.to_h, event: 'decline') if stream.reason
      ensure
        sse&.close
      end
    end
  end
end
