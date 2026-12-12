# frozen_string_literal: true

# =============================================================================
# DecreeUnheardEvent — a decree had no house to go to
# =============================================================================
#
# Features exercised:
#   - A payload schema for the default decline payload
#
# Ravens::BroadcastDecree emits this with `on: :decline` and no `with:`, so
# the payload is the reason itself: its code, kind, message and data.
class DecreeUnheardEvent < Servus::Event
  schema payload: {
    type: "object",
    required: %w[code kind message],
    properties: {
      code: { "type" => "string", "example" => "not_found" },
      kind: { "type" => "string", "example" => "not_found" },
      message: { "type" => "string", "example" => "No house is left to hear the decree" }
    }
  }
end
