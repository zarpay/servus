# frozen_string_literal: true

module IronBank
  module Loans
    module Request
      # =======================================================================
      # IronBank::Loans::Request::Service — a failure from a nested group
      # =======================================================================
      #
      # Features exercised:
      #   - A full code two groups deep: :"iron_bank.loans.declined"
      #   - A message that comes from I18n, interpolated with the failure's data
      #   - `message:` given to `failure`, which wins over every other source
      #   - A code with no message anywhere, which reads as its kind in words
      #   - A `failure:` schema on the service: the codes it may fail with, and
      #     data rules of its own, checked alongside the catalog entry's
      #
      # -----------------------------------------------------------------------
      # Codes are written in full
      # -----------------------------------------------------------------------
      #
      # A failure names the whole code, whatever module the service is in:
      # :"iron_bank.loans.declined" and :"iron_bank.frozen". A code the catalog
      # does not have raises, with the nearest codes it does have.
      #
      # -----------------------------------------------------------------------
      # Two schemas for one failure
      # -----------------------------------------------------------------------
      #
      # The catalog entry for iron_bank.loans.declined says its data has an
      # `amount`. That holds wherever the code is used. This service adds a
      # contract of its own with `schema failure:`, which describes the whole
      # error as a client receives it: its `code`, `kind` and `data`.
      #
      # - The `code` enum lists every code the service may fail with,
      #   including the ones ApplicationService's rescue_from produces. A
      #   failure with any other code raises Servus::InvalidResultError.
      # - `anyOf` says the Iron Bank's own failures name the `house`: either
      #   the code is another one, or the data has a house. Schemas are read
      #   as draft-06, which has no `if`/`then`. The shared failures carry no
      #   house, so the rule is only for the Iron Bank's codes.
      #
      # A failure is checked against both schemas, and breaking either raises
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
          failure: {
            type: "object",
            properties: {
              code: { "enum" => %w[iron_bank.frozen iron_bank.loans.declined record_not_found upstream_timeout record_invalid] }
            },
            anyOf: [
              { properties: { code: { "not" => { "enum" => %w[iron_bank.frozen iron_bank.loans.declined] } } } },
              {
                properties: {
                  data: {
                    type: "object",
                    required: %w[house],
                    properties: { house: { "type" => "string", "example" => "Stark" } }
                  }
                }
              }
            ]
          }
        )

        lazily :house, finds: House

        def initialize(house:, amount:, plea: nil)
          @house = house
          @amount = amount
          @plea = plea
        end

        def call
          failure(:"iron_bank.frozen", data: { house: house.name }) if house.attainted?
          decline if @amount > LIMIT

          success(house: house.name, lent: @amount)
        end

        private

        # Without a plea, the message is the one in config/locales/en.yml:
        # the catalog entry has none, and I18n is asked before the catalog
        # anyway. A plea gets an answer written here, and `message:` wins over
        # both.
        def decline
          failure(:"iron_bank.loans.declined", data: refusal) unless @plea

          failure(:"iron_bank.loans.declined", data: refusal, message: "The Iron Bank is unmoved by '#{@plea}'")
        end

        def refusal
          { house: house.name, amount: @amount }
        end
      end
    end
  end
end
