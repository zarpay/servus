# frozen_string_literal: true

module IronBank
  module Loans
    module Request
      # =======================================================================
      # IronBank::Loans::Request::Service — a decline from a nested group
      # =======================================================================
      #
      # Features exercised:
      #   - A full code two groups deep: :"iron_bank.loans.declined"
      #   - A message that comes from I18n, interpolated with the decline's data
      #   - `message:` given to `decline`, which wins over every other source
      #   - A code with no message anywhere, which reads as its kind in words
      #   - A `decline:` schema on the service: the codes it may decline with, and
      #     data rules of its own, checked alongside the catalog entry's
      #
      # -----------------------------------------------------------------------
      # Codes are written in full
      # -----------------------------------------------------------------------
      #
      # A decline names the whole code, whatever module the service is in:
      # :"iron_bank.loans.declined" and :"iron_bank.frozen". A code the catalog
      # does not have raises, with the nearest codes it does have.
      #
      # -----------------------------------------------------------------------
      # Two schemas for one decline
      # -----------------------------------------------------------------------
      #
      # The catalog entry for iron_bank.loans.declined says its data has an
      # `amount`. That holds wherever the code is used. This service adds a
      # contract of its own with `schema decline:`, which describes the whole
      # reason as a client receives it: its `code`, `kind` and `data`.
      #
      # - The `code` enum lists every code the service may decline with,
      #   including the ones ApplicationService's rescue_from produces. A
      #   decline with any other code raises Servus::InvalidResultError.
      # - `if`/`then` on the code says the Iron Bank's own declines name the
      #   `house`. The shared declines carry no house, so the rule is only for
      #   the Iron Bank's codes.
      #
      # A decline is checked against both schemas, and breaking either raises
      # Servus::InvalidResultError.
      class Service < ApplicationService
        LIMIT = 10_000

        schema(
          arguments: {
            type: "object",
            required: %w[house amount],
            properties: {
              house: { "description" => "A House or its id" },
              amount: { "$ref" => "#/core/$defs/gold_dragons", "minimum" => 1 },
              plea: { "type" => "string", "example" => "Winter is coming" }
            }
          },
          result: {
            type: "object",
            required: %w[house lent],
            properties: {
              house: { "type" => "string", "example" => "Stark" },
              lent: { "$ref" => "#/core/$defs/gold_dragons" }
            }
          },
          decline: {
            type: "object",
            properties: {
              code: { "enum" => %w[iron_bank.frozen iron_bank.loans.declined record_not_found upstream_timeout record_invalid] }
            },
            if: { properties: { code: { "enum" => %w[iron_bank.frozen iron_bank.loans.declined] } } },
            then: {
              properties: {
                data: {
                  type: "object",
                  required: %w[house],
                  properties: { house: { "type" => "string", "example" => "Stark" } }
                }
              }
            }
          }
        )

        lazily :house, finds: House

        def call
          decline(:"iron_bank.frozen", data: { house: house.name }) if house.attainted?
          refuse_loan if amount > LIMIT

          complete(house: house.name, lent: amount)
        end

        private

        # Without a plea, the message is the one in config/locales/en.yml:
        # the catalog entry has none, and I18n is asked before the catalog
        # anyway. A plea gets an answer written here, and `message:` wins over
        # both.
        def refuse_loan
          decline(:"iron_bank.loans.declined", data: refusal) unless plea

          decline(:"iron_bank.loans.declined", data: refusal, message: "The Iron Bank is unmoved by '#{plea}'")
        end

        def refusal
          { house: house.name, amount: amount }
        end
      end
    end
  end
end
