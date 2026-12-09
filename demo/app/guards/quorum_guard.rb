# frozen_string_literal: true

# =============================================================================
# QuorumGuard — a guard whose data fills its message
# =============================================================================
#
# Features exercised:
#   - A top-level catalog code whose message names two values of the data
#
# The block runs in the guard, so it reads the guard's arguments.
class QuorumGuard < Servus::Guard
  error :quorum_not_met do
    { needed: needed, present: witnesses.count }
  end

  def test?
    witnesses.count >= needed
  end
end
