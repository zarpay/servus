# frozen_string_literal: true

# =============================================================================
# UrgentDecreeEvent — an urgent decree has left for the realm
# =============================================================================
#
# Features exercised:
#   - enqueue ..., job_options: the scheduling options nested in one hash
#
# `job_options:` takes the same keys as the options beside it (queue:,
# priority:, wait:, wait_until:) and is merged over them.
class UrgentDecreeEvent < Servus::Event
  schema payload: {
    type: "object",
    required: %w[ravens_sent issued_by],
    properties: {
      ravens_sent: { "type" => "integer", "example" => 3 },
      issued_by: Servus::Schema.ref("core", "$defs", "record_id")
    }
  }

  enqueue Ravens::DispatchMessage::Service, job_options: { queue: :urgent_ravens, priority: 0 } do |payload|
    { house_id: payload[:issued_by], message: "Your urgent decree left for #{payload[:ravens_sent]} houses" }
  end
end
