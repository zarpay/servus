# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::MusterForbiddenEvent — emitted by `error!`
    # ===========================================================================
    #
    # Emitted before the Servus::Failure leaves CallBanners, so the reaction is
    # enqueued even though the call raises.
    class MusterForbiddenEvent < Servus::Event
      event_name :proving_async_muster_forbidden

      schema payload: {
        type: "object",
        required: %w[house_id code],
        properties: {
          house_id: { "$ref" => "#/core/$defs/record_id" },
          code: { "type" => "string", "enum" => ["proving_async.banners_forbidden"] }
        }
      }

      enqueue SendRaven::Service, queue: :refusals do |payload|
        { house_id: payload[:house_id], message: "The crown forbids the muster (#{payload[:code]})" }
      end
    end
  end
end
