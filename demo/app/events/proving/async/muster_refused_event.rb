# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::MusterRefusedEvent — emitted on a failure
    # ===========================================================================
    #
    # Its payload is built by CallBanners' `refusal_payload`, from the failure.
    # The house is told why, by raven, unless the message is empty.
    class MusterRefusedEvent < Servus::Event
      event_name :proving_async_muster_refused

      schema payload: {
        type: "object",
        required: %w[house_id swords message],
        properties: {
          house_id: { "$ref" => "#/core/$defs/record_id" },
          swords: { "type" => "integer" },
          message: { "type" => "string" }
        }
      }

      enqueue SendRaven::Service, queue: :refusals, unless: ->(payload) { payload[:message].blank? } do |payload|
        { house_id: payload[:house_id], message: payload[:message] }
      end
    end
  end
end
