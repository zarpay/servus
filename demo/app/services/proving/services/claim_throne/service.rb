# frozen_string_literal: true

module Proving
  module Services
    module ClaimThrone
      # =======================================================================
      # Proving::Services::ClaimThrone::Service — press a claim to the throne
      # =======================================================================
      #
      # Features exercised:
      #   - `lazily` by name, required (`claimant`) and optional (`rival`)
      #   - `decline` from `call` and from a private method
      #   - `decline` with `message:`, which replaces the catalog's
      #   - A decline whose message is only in I18n, translated into Spanish
      #   - A decline schema that lists the codes (`code` enum) and, with
      #     draft-07 `if`/`then`, asks more of one code's data than the
      #     catalog entry does
      #   - A result schema with `if`/`then`/`else`
      #
      # ---------------------------------------------------------------------------
      # The claim
      # ---------------------------------------------------------------------------
      #
      #   attainted claimant             decline, throne.claimant_attainted
      #   a rival that is not loyal      decline, throne.claim_contested,
      #                                  with a message naming the rebellion
      #   any other rival                decline, throne.claim_contested
      #   a neutral claimant, no rival   complete, not crowned, with a reason
      #   a loyal claimant, no rival     complete, crowned, with a ruler
      class Service < ApplicationService
        CODES = %w[
          proving_services.throne.claimant_attainted
          proving_services.throne.claim_contested
          record_not_found
        ].freeze

        schema(
          arguments: {
            type: "object",
            required: %w[claimant],
            properties: {
              claimant: { "type" => %w[string object], "description" => "A House, or its name" },
              rival: { "type" => %w[string object null], "description" => "A House, or its name" }
            }
          },
          result: {
            type: "object",
            required: %w[crowned],
            properties: {
              crowned: { "type" => "boolean" },
              ruler: { "type" => "string" },
              reason: { "type" => "string" }
            },
            if: { properties: { crowned: { const: true } } },
            then: { required: %w[ruler] },
            else: { required: %w[reason] }
          },
          decline: {
            type: "object",
            required: %w[code],
            properties: { code: { "enum" => CODES } },
            # The catalog requires only `house` for a contested claim. This
            # service always names the rival too, and its schema says so.
            if: { properties: { code: { const: "proving_services.throne.claim_contested" } } },
            then: { properties: { data: { required: %w[house rival] } } }
          }
        )

        lazily :claimant, finds: House, by: :name
        lazily :rival, finds: House, by: :name, optional: true

        def call
          if claimant.attainted?
            decline(:"proving_services.throne.claimant_attainted", data: { house: claimant.name })
          end
          contest! if rival

          return complete(crowned: false, reason: "House #{claimant.name} keeps to its lands") if claimant.standing == "neutral"

          complete(crowned: true, ruler: claimant.name)
        end

        private

        def contest!
          data = { house: claimant.name, rival: rival.name }
          decline(:"proving_services.throne.claim_contested", data: data) if rival.standing == "loyal"

          decline(
            :"proving_services.throne.claim_contested",
            data: data,
            message: "House #{rival.name} rises in open rebellion against House #{claimant.name}"
          )
        end
      end
    end
  end
end
