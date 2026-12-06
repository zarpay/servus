# frozen_string_literal: true

module Servus
  module Testing
    # Helpers for specs of services that stream, and of the actions that send
    # their streams.
    #
    # @example
    #   RSpec.configure { |config| config.include Servus::Testing::StreamHelpers }
    module StreamHelpers
      # One server-sent event read back from a response body.
      SseEvent = Struct.new(:event, :data, keyword_init: true)

      # Reads a streaming service's response to its end.
      #
      # @param response [Servus::Response] a success whose data is a stream
      # @return [Array<Object>] every chunk the stream wrote
      #
      # @example
      #   result = Reports::LedgerExport::Service.call(range: range)
      #   expect(service_stream_chunks(result)).to all(include(:id, :amount))
      def service_stream_chunks(response)
        response.data.to_a
      end

      # Parses the server-sent events of a response body.
      #
      # @param response [ActionDispatch::TestResponse]
      # @return [Array<SseEvent>] each with its +event+ name, and its +data+ parsed from JSON
      #
      # @example
      #   get reply_path
      #   expect(sse_events(response).map(&:event)).to eq(%w[token token error])
      def sse_events(response)
        response.body.split("\n\n").map { |frame| sse_event(frame) }
      end

      private

      def sse_event(frame)
        fields = frame.lines(chomp: true).to_h { |line| line.split(': ', 2) }

        SseEvent.new(event: fields['event'], data: JSON.parse(fields['data']))
      end
    end
  end
end
