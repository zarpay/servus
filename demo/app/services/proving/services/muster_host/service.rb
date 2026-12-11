# frozen_string_literal: true

module Proving
  module Services
    module MusterHost
      # =======================================================================
      # Proving::Services::MusterHost::Service — call the banners
      # =======================================================================
      #
      # Features exercised:
      #   - Arguments inherited whole from CampaignService: this class declares
      #     no schema of its own, and takes exactly what its parent lists
      #   - Defaults: `banners` [], `orders` {}, `season` "summer"
      #   - Reading arguments through their private readers
      #   - `failure` from `call` with no data (the catalog's message as written)
      #   - `failure` from a private method, with data, whose message is in I18n
      #   - `failure` with data that fills a catalog message, translated in the
      #     Spanish locale file
      #
      # ---------------------------------------------------------------------------
      # A host
      # ---------------------------------------------------------------------------
      #
      # The host is the liege house and every banner sworn to it. Each house
      # brings SWORDS_PER_HOUSE swords, half that in autumn, when the harvest
      # keeps men home; a host needs MINIMUM_SWORDS. Nobody marches in winter.
      class Service < CampaignService
        SWORDS_PER_HOUSE = 500
        MINIMUM_SWORDS   = 1_000

        def call
          decline(:"proving_services.host.winter_march") if season == "winter"
          require_banners!

          host = [house.name, *banners]
          swords = host.size * SWORDS_PER_HOUSE
          swords /= 2 if season == "autumn"
          if swords < MINIMUM_SWORDS
            decline(:"proving_services.host.too_small", data: { house: house.name, swords: swords, needed: MINIMUM_SWORDS })
          end

          complete(house: house.name, host: host, swords: swords, season: season, march_to: march_to)
        end

        private

        # Ends the service from here: `failure` needs no `return` in `call`.
        def require_banners!
          return if banners.any?

          decline(:"proving_services.host.no_banners", data: { house: house.name })
        end

        # `orders` is the caller's Hash, or this call's copy of the default {}.
        # Its keys may be Symbols or Strings, so both are read.
        def march_to
          orders.to_h.stringify_keys.fetch("march_to", "the Wall")
        end
      end
    end
  end
end
