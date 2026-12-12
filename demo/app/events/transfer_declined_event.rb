# frozen_string_literal: true

# =============================================================================
# TransferDeclinedEvent and TransferErrorEvent — the unhappy paths
# =============================================================================
#
# Features exercised:
#   - Events for the :decline and :error! emission triggers
#
# -----------------------------------------------------------------------------
# Why decline payloads need a builder
# -----------------------------------------------------------------------------
#
# The default payload for the :complete trigger is `result.data` — a Hash, which
# a payload schema can describe directly.
#
# For :decline and :error! the default is `result.reason`, which is a
# Servus::Reason *object*, not a Hash. It will not satisfy a
# `type: 'object', properties: {...}` schema.
#
# So any decline event with a schema needs its producer to build the payload —
# see `reason_payload` in Treasury::TransferGold::Service, which both triggers
# share via `with:`.
class TransferDeclinedEvent < Servus::Event
  schema payload: {
    type: "object",
    required: %w[reason detail],
    properties: {
      from_vault_id: { "$ref" => "#/core/$defs/record_id" },
      reason: { "type" => "string", "example" => "insufficient_gold" },
      detail: { "type" => "string", "example" => "Vault holds 100 dragons, needs 500" }
    }
  }
end
