# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Testing::EventCapture do
  let(:service_class) do
    stub_const(
      'Captured::Service',
      Class.new(Servus::Base) do
        emits :gold_counted, on: :complete

        def call
          complete({ count: 3 })
        end
      end
    )
  end

  after do
    Servus::Events::Bus.clear
  end

  describe '.capture' do
    it 'returns each event the block emitted, by name' do
      events = described_class.capture { service_class.call }

      expect(events.map(&:name)).to eq([:gold_counted])
    end

    it 'gives each event its payload without the metadata' do
      events = described_class.capture { service_class.call }

      expect(events.first.payload).to eq({ count: 3 })
    end

    it 'gives each event its metadata' do
      events = described_class.capture { service_class.call }

      expect(events.first.metadata).to be_a(Servus::Events::Metadata)
    end

    it 'returns no events when the block emits none' do
      expect(described_class.capture { nil }).to be_empty
    end

    it 'stops listening once the block has run' do
      described_class.capture { nil }

      expect(described_class.capture { nil }).to be_empty
    end
  end

  describe '.name_of' do
    it 'returns a Symbol as it is' do
      expect(described_class.name_of(:gold_counted)).to eq(:gold_counted)
    end

    it "returns an Event class's name" do
      event_class = Class.new(Servus::Event) do
        event_name :gold_counted
      end

      expect(described_class.name_of(event_class)).to eq(:gold_counted)
    end
  end
end
