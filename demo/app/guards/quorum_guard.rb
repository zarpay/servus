# frozen_string_literal: true

# =============================================================================
# QuorumGuard — a guard whose data fills its message
# =============================================================================
#
# Features exercised:
#   - A top-level catalog code whose message names two values of the data
#   - A guard with more than one argument
class QuorumGuard < Servus::Guard
  schema arguments: {
    type: "object",
    required: %w[witnesses needed],
    properties: {
      witnesses: { "type" => "array", "description" => "The witnessing houses" },
      needed: { "type" => "integer", "minimum" => 1 }
    }
  }

  def verify
    present = witnesses.count
    return if present >= needed

    decline(:quorum_not_met, data: { needed: needed, present: present })
  end
end
