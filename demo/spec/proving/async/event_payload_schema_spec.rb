# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# config.require_event_payload_schema, on and off
# =============================================================================
#
# This app turns it on in config/initializers/servus.rb. Each example below
# runs with the value it names and puts the app's value back afterwards.
#
# Two things have no schema to check against:
#   - an Event class with no `schema payload:` (Proving::Async::RumourSpreadEvent)
#   - an event name no Event class is registered for
RSpec.describe "config.require_event_payload_schema" do
  let(:house) { create(:house) }

  # A service that emits a name no Event class answers to.
  let(:gossip) do
    stub_const("Proving::Async::Gossip", Class.new(ApplicationService) do
      schema arguments: { type: "object" }
      emits :proving_async_unheard_whisper, on: :complete
      def call = complete(whisper: "The queen's children are not the king's")
    end)
  end

  it "is on in this app, and off by default" do
    expect(Servus.config.require_event_payload_schema).to be(true)
    expect(Servus::Config.new.require_event_payload_schema).to be(false)
  end

  context "when on" do
    around { |example| with_servus_config(require_event_payload_schema: true) { example.run } }

    it "refuses to emit an Event class with no payload schema" do
      expect { Proving::Async::RumourSpreadEvent.emit(whisper: "Dragons in the east") }
        .to raise_error(Servus::SchemaRequiredError, /Proving::Async::RumourSpreadEvent schema missing/)
    end

    it "refuses a service's emits for a name no Event class answers to, naming both" do
      expect { gossip.call }
        .to raise_error(Servus::SchemaRequiredError, /Proving::Async::Gossip emits :proving_async_unheard_whisper/)
    end

    it "still checks a payload against a schema that is there" do
      expect { Proving::Async::QuietMusterEvent.emit(house_id: "one") }.to raise_error(Servus::InvalidEventError)
    end

    it "is checked as the event is emitted, so nothing reaches subscribers" do
      events = record_events do
        expect { Proving::Async::RumourSpreadEvent.emit(whisper: "x") }.to raise_error(Servus::SchemaRequiredError)
      end

      expect(events).to be_empty
    end
  end

  context "when off" do
    around { |example| with_servus_config(require_event_payload_schema: false) { example.run } }

    it "emits an Event class with no payload schema, unchecked" do
      expect { Proving::Async::RumourSpreadEvent.emit(whisper: "Dragons in the east", anything: [1, nil]) }
        .to emit_event(:proving_async_rumour_spread).with(whisper: "Dragons in the east", anything: [1, nil])
    end

    it "lets a service emit a name no Event class answers to; subscribers still hear it" do
      expect { gossip.call }
        .to emit_event(:proving_async_unheard_whisper).with(whisper: "The queen's children are not the king's")
    end

    it "enqueues nothing for a name with no Event class" do
      expect { gossip.call }.not_to have_enqueued_job
    end

    it "still checks a payload against a schema that is there" do
      expect { Proving::Async::QuietMusterEvent.emit(house_id: "one") }.to raise_error(Servus::InvalidEventError)
    end
  end
end
