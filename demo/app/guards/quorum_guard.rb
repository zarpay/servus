# frozen_string_literal: true

# =============================================================================
# QuorumGuard — a guard with no code, and a message built by a Proc
# =============================================================================
#
# Features exercised:
#   - A guard that declares no `error`
#   - `message` given a Proc
#
# Without `error` the guard fails with the kind :unprocessable and no catalog
# code. That is enough for a rule nobody needs to tell apart from other
# failures, and it is refused under `config.error_catalog = :strict`.
#
# A Proc message runs in the guard, so it reads the guard's arguments and can
# build a sentence a template could not, like this one with its plural.
class QuorumGuard < Servus::Guard
  message -> { "Needs #{needed} #{'witness'.pluralize(needed)}, has #{witnesses.count}" }

  def test?
    witnesses.count >= needed
  end
end
