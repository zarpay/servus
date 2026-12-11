# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::RecordedSigilGuard — a code and nothing else
  # ===========================================================================
  #
  # Features exercised:
  #   - `failure` with a code alone, for a message with nothing to fill in
  #   - A guard in a module, named in full where it is used
  class RecordedSigilGuard < Servus::Guard
    schema arguments: {
      type: "object",
      required: %w[house],
      properties: {
        house: { "type" => "object", "description" => "A House" }
      }
    }

    def verify
      decline(:"citadel.sigil_unrecorded") if house.sigil.blank?
    end
  end
end
