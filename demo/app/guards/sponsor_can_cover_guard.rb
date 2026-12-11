# frozen_string_literal: true

# =============================================================================
# SponsorCanCoverGuard — a translated message, filled from the decline's data
# =============================================================================
#
# Features exercised:
#   - A catalog message in the default language, with its Spanish translation
#     in config/locales/es.yml under servus.codes.treasury.sponsor_cannot_cover
#   - A guard enforced from a private method of the service, which it ends
#     all the same
class SponsorCanCoverGuard < Servus::Guard
  schema arguments: {
    type: "object",
    required: %w[sponsor amount],
    properties: {
      sponsor: { "type" => "object", "description" => "The sponsoring House" },
      amount: { "$ref" => "#/core/$defs/gold_dragons" }
    }
  }

  def verify
    return if sponsor.vault.gold_dragons >= amount

    decline(:"treasury.sponsor_cannot_cover", data: { sponsor: sponsor.name, amount: amount })
  end
end
