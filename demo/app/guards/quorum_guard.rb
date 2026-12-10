# frozen_string_literal: true

# =============================================================================
# QuorumGuard — a guard whose data fills its message
# =============================================================================
#
# Features exercised:
#   - A top-level catalog code whose message names two values of the data
#   - A guard with more than one argument
class QuorumGuard < Servus::Guard
  def initialize(witnesses:, needed:)
    @witnesses = witnesses
    @needed = needed
  end

  def verify
    present = @witnesses.count
    return if present >= @needed

    failure(:quorum_not_met, data: { needed: @needed, present: present })
  end
end
