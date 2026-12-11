# frozen_string_literal: true

require 'rails_helper'
require 'servus/testing'

RSpec.describe 'Streaming a service from a controller', type: :request do
  include Servus::Testing::StreamHelpers

  before(:all) do
    Rails.application.routes.draw do
      get 'ledger/body', to: 'streaming_spec_ledger#body'
      get 'ledger/events', to: 'streaming_spec_events#events'
    end
  end

  after(:all) { Rails.application.reload_routes! }

  before do
    stub_const(
      'Reports::LedgerExport',
      Class.new(Servus::Base) do
        schema arguments: {
          type: 'object',
          properties: {
            locked: { type: 'boolean', default: false }
          }
        }

        def call
          stream do |out|
            out << { id: 1, memo: 'Tax, harvest' }
            out << { id: 2, memo: 'Tolls' }
            decline(:account_frozen, message: 'Ledger locked') if locked
          end
        end
      end
    )

    stub_const(
      'StreamingSpecLedgerController',
      Class.new(ActionController::Base) do
        def body
          call_service Reports::LedgerExport do |on|
            on.complete do |stream|
              stream_body(stream, content_type: 'application/x-ndjson') do |row|
                "#{row.to_json}\n"
              end
            end
          end
        end
      end
    )

    stub_const(
      'StreamingSpecEventsController',
      Class.new(ActionController::Base) do
        include ActionController::Live

        def events
          call_service Reports::LedgerExport, locked: params[:locked].present? do |on|
            on.complete { |stream| stream_sse stream, event: 'row' }
          end
        end
      end
    )
  end

  describe 'stream_body' do
    before { get '/ledger/body' }

    it 'sends what the block writes for each value' do
      expect(response.body.lines.map { |line| JSON.parse(line) }).to eq(
        [{ 'id' => 1, 'memo' => 'Tax, harvest' }, { 'id' => 2, 'memo' => 'Tolls' }]
      )
    end

    it 'sends the content type it is given' do
      expect(response.media_type).to eq('application/x-ndjson')
    end
  end

  describe 'stream_sse' do
    context 'with a stream that completes' do
      before { get '/ledger/events' }

      it 'sends the event-stream content type' do
        expect(response.media_type).to eq('text/event-stream')
      end

      it 'sends each value as an event' do
        expect(sse_events(response)).to eq(
          [
            described_event('row', 'id' => 1, 'memo' => 'Tax, harvest'),
            described_event('row', 'id' => 2, 'memo' => 'Tolls')
          ]
        )
      end
    end

    it 'ends a stream that declines with a decline event carrying the reason' do
      get '/ledger/events', params: { locked: true }

      expect(sse_events(response).last).to eq(
        described_event(
          'decline',
          {
            'code' => 'account_frozen',
            'kind' => 'conflict',
            'message' => 'Ledger locked',
            'data' => nil
          }
        )
      )
    end

    def described_event(name, data)
      Servus::Testing::StreamHelpers::SseEvent.new(event: name, data: data)
    end
  end
end
