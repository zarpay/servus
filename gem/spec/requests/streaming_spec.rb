# frozen_string_literal: true

require 'rails_helper'
require 'servus/testing'

RSpec.describe 'Streaming a service from a controller', type: :request do
  include Servus::Testing::StreamHelpers

  before(:all) do
    Rails.application.routes.draw do
      get 'ledger/body', to: 'streaming_spec_ledger#body'
      get 'ledger/custom', to: 'streaming_spec_ledger#custom'
      get 'ledger/events', to: 'streaming_spec_events#events'
    end
  end

  after(:all) { Rails.application.reload_routes! }

  before do
    stub_const('Reports::LedgerExport', Class.new(Servus::Base) do
      def initialize(locked: false)
        @locked = locked
      end

      def call
        stream do |out|
          out << { id: 1, memo: 'Tax, harvest' }
          out << { id: 2, memo: 'Tolls' }
          out.fail!(:conflict, message: 'Ledger locked') if @locked
        end
      end
    end)

    stub_const('StreamingSpecLedgerController', Class.new(ActionController::Base) do
      def body
        call_service Reports::LedgerExport do |on|
          on.success { |stream| stream_body stream, as: params.fetch(:as, :ndjson).to_sym, filename: params[:filename] }
        end
      end

      def custom
        call_service Reports::LedgerExport do |on|
          on.success { |stream| stream_body(stream, as: :text) { |row| "#{row[:id]};" } }
        end
      end
    end)

    stub_const('StreamingSpecEventsController', Class.new(ActionController::Base) do
      include ActionController::Live

      def events
        call_service Reports::LedgerExport, locked: params[:locked].present? do |on|
          on.success { |stream| stream_sse stream, event: 'row' }
        end
      end
    end)
  end

  describe 'stream_body' do
    it 'sends each chunk as a line of JSON by default' do
      get '/ledger/body'

      expect(response.media_type).to eq('application/x-ndjson')
      expect(response.body.lines.map { |line| JSON.parse(line) }).to eq(
        [{ 'id' => 1, 'memo' => 'Tax, harvest' }, { 'id' => 2, 'memo' => 'Tolls' }]
      )
    end

    it 'sends CSV under a header row of the first chunk’s keys' do
      get '/ledger/body', params: { as: :csv }

      expect(response.media_type).to eq('text/csv')
      expect(response.body).to eq(%(id,memo\n1,"Tax, harvest"\n2,Tolls\n))
    end

    it 'has the browser download the body when given a filename' do
      get '/ledger/body', params: { as: :csv, filename: 'ledger.csv' }

      expect(response.headers['Content-Disposition']).to include('attachment', 'filename="ledger.csv"')
    end

    it 'serializes with the block it is given' do
      get '/ledger/custom'

      expect(response.media_type).to eq('text/plain')
      expect(response.body).to eq('1;2;')
    end
  end

  describe 'stream_sse' do
    it 'sends each chunk as an event' do
      get '/ledger/events'

      expect(response.media_type).to eq('text/event-stream')
      expect(sse_events(response)).to eq(
        [
          described_event('row', 'id' => 1, 'memo' => 'Tax, harvest'),
          described_event('row', 'id' => 2, 'memo' => 'Tolls')
        ]
      )
    end

    it 'ends a stream that fails with an error event carrying the error' do
      get '/ledger/events', params: { locked: true }

      expect(sse_events(response).last).to eq(
        described_event('error', { 'code' => 'conflict', 'kind' => 'conflict', 'message' => 'Ledger locked',
                                   'data' => nil })
      )
    end

    def described_event(name, data)
      Servus::Testing::StreamHelpers::SseEvent.new(event: name, data: data)
    end
  end

  describe 'service_stream_chunks' do
    it 'reads a streaming response to its end' do
      expect(service_stream_chunks(Reports::LedgerExport.call).map { |row| row[:id] }).to eq([1, 2])
    end
  end
end
