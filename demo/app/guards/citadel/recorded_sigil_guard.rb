# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::RecordedSigilGuard — a code and nothing else
  # ===========================================================================
  #
  # Features exercised:
  #   - `error` with no block, for a message with nothing to fill in
  class RecordedSigilGuard < Servus::Guard
    error :"citadel.sigil_unrecorded"

    def test?
      house.sigil.present?
    end
  end
end
