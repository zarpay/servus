# frozen_string_literal: true

# =============================================================================
# UrgentDecreeEvent — an urgent decree has left for the realm
# =============================================================================
#
# Features exercised:
#   - enqueue ..., queue: and priority:, the scheduling of every reaction
#
# `enqueue` takes ActiveJob's scheduling options, queue:, priority:, wait:
# and wait_until:, beside the service. Any other option raises when the
# class loads.
class UrgentDecreeEvent < Servus::Event
  schema payload: {
    type: "object",
    required: %w[ravens_sent issued_by],
    properties: {
      ravens_sent: { "type" => "integer", "example" => 3 },
      issued_by: { "$ref" => "#/core/$defs/record_id" }
    }
  }

  enqueue Ravens::DispatchMessage::Service, queue: :urgent_ravens, priority: 0 do |payload|
    { house_id: payload[:issued_by], message: "Your urgent decree left for #{payload[:ravens_sent]} houses" }
  end
end
