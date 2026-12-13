# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::RavenReadiedEvent — a call's data, passed straight through
    # ===========================================================================
    #
    # Emitted by Proving::Async::ReadyRaven::Service with its default payload,
    # the call's data. That data is not a Hash: it wraps one, so that a caller
    # can read `data.house_id`. The `enqueue` below has no block, so Servus
    # turns it into the Hash of arguments SendRaven is called with.
    #
    # Features exercised:
    #   - `enqueue` with no block, given a completed call's data
    class RavenReadiedEvent < Servus::Event
      schema payload: {
        type: "object",
        required: %w[house_id message],
        properties: {
          house_id: { "$ref" => "#/core/$defs/record_id" },
          message: { "type" => "string" }
        }
      }

      enqueue SendRaven::Service
    end
  end
end
