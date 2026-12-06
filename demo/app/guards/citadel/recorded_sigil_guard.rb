# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::RecordedSigilGuard — a plain message
  # ===========================================================================
  #
  # Features exercised:
  #   - `message` given a String and no block
  #
  # A message with nothing to interpolate needs no data block.
  class RecordedSigilGuard < Servus::Guard
    message "The Citadel has no sigil on record for this house"

    def test?
      house.sigil.present?
    end
  end
end
