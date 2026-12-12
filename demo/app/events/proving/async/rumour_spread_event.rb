# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::RumourSpreadEvent — an Event class with no payload schema
    # ===========================================================================
    #
    # A rumour has no contract: anyone may say anything. This app sets
    # `config.require_event_payload_schema = true`, so emitting it raises
    # Servus::SchemaRequiredError. With the setting off it is emitted unchecked.
    # spec/proving/async/event_payload_schema_spec.rb runs it both ways.
    class RumourSpreadEvent < Servus::Event
      event_name :proving_async_rumour_spread
    end
  end
end
