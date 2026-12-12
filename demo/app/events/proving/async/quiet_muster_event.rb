# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::QuietMusterEvent — an event nothing enqueues for
    # ===========================================================================
    #
    # A muster that was not proclaimed. Only subscribers hear it (the
    # spymaster's `Bus.subscribe_all`), so it declares no `enqueue`.
    class QuietMusterEvent < Servus::Event
      event_name :proving_async_quiet_muster

      schema payload: {
        type: "object",
        required: %w[house_id],
        properties: { house_id: { "$ref" => "#/core/$defs/record_id" } }
      }
    end
  end
end
