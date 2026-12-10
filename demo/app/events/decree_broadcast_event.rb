# frozen_string_literal: true

# =============================================================================
# DecreeBroadcastEvent — a decree has left for the realm
# =============================================================================
#
# Features exercised:
#   - subject: the record an event is about, in the event's metadata
#   - enqueue ..., unless: a reaction skipped when the lambda is true
#
# -----------------------------------------------------------------------------
# Payload and metadata
# -----------------------------------------------------------------------------
#
# The payload is the decree's own data. Who issued the call, which service
# emitted the event, and when, travel beside it as metadata, so the schema
# never has to declare them. `subject :issued_by` names the house the event
# is about, and puts its id in the metadata too.
#
# The issuer gets a receipt, unless the decree was urgent: UrgentDecreeEvent
# sends its own.
class DecreeBroadcastEvent < Servus::Event
  schema payload: {
    type: "object",
    required: %w[ravens_sent issued_by],
    properties: {
      ravens_sent: { "type" => "integer", "example" => 3 },
      issued_by: { "$ref" => "#/core/$defs/record_id" },
      urgent: { "type" => "boolean", "example" => false }
    }
  }

  subject :issued_by

  enqueue Ravens::DispatchMessage::Service, queue: :ravens, unless: ->(payload) { payload[:urgent] } do |payload|
    { house_id: payload[:issued_by], message: "Your decree left for #{payload[:ravens_sent]} houses" }
  end
end
