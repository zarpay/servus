# frozen_string_literal: true

# =============================================================================
# DecreeBroadcastEvent — a decree has left for the realm
# =============================================================================
#
# Features exercised:
#   - A payload schema that requires what the payload enricher adds
#   - enqueue ..., unless: a reaction skipped when the lambda is true
#
# -----------------------------------------------------------------------------
# `emitted_by`
# -----------------------------------------------------------------------------
#
# Ravens::BroadcastDecree does not put `emitted_by` in its result. The
# `event_payload_enricher` in config/initializers/servus.rb adds it to every
# payload a service emits, before the payload is validated — so this schema
# can require it.
#
# The issuer gets a receipt, unless the decree was urgent: UrgentDecreeEvent
# sends its own.
class DecreeBroadcastEvent < Servus::Event
  schema payload: {
    type: "object",
    required: %w[ravens_sent issued_by emitted_by],
    properties: {
      ravens_sent: { "type" => "integer", "example" => 3 },
      issued_by: Servus::Schema.ref("core", "$defs", "record_id"),
      urgent: { "type" => "boolean", "example" => false },
      emitted_by: { "type" => "string", "example" => "Ravens::BroadcastDecree::Service" }
    }
  }

  enqueue Ravens::DispatchMessage::Service, queue: :ravens, unless: ->(payload) { payload[:urgent] } do |payload|
    { house_id: payload[:issued_by], message: "Your decree left for #{payload[:ravens_sent]} houses" }
  end
end
