# frozen_string_literal: true

module Servus
  module Testing
    # Helpers for specs of actions that send a stream.
    #
    # @example
    #   RSpec.configure { |config| config.include Servus::Testing::StreamHelpers }
    module StreamHelpers
      # One server-sent event read back from a response body.
      SseEvent = Struct.new(:event, :data, keyword_init: true)

      # Parses the server-sent events of a response body.
      #
      # @param response [ActionDispatch::TestResponse]
      # @return [Array<SseEvent>] each with its +event+ name and its +data+:
      #   parsed from JSON when it is JSON, else the text as sent, its
      #   +data:+ lines joined by newlines
      #
      # @example
      #   get reply_path
      #   expect(sse_events(response).map(&:event)).to eq(%w[token token decline])
      def sse_events(response)
        response.body.split("\n\n").map { |frame| sse_event(frame) }
      end

      private

      def sse_event(frame)
        event      = nil
        data_lines = []

        frame.lines(chomp: true).each do |line|
          field, value = line.split(': ', 2)
          event        = value if field == 'event'
          data_lines << value if field == 'data'
        end

        SseEvent.new(event: event, data: sse_data(data_lines.join("\n")))
      end

      # Rails sends a String as it is and anything else as JSON.
      def sse_data(text)
        JSON.parse(text)
      rescue JSON::ParserError
        text
      end
    end
  end
end
