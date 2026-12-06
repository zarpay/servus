# frozen_string_literal: true

module IronBank
  module Loans
    module Request
      # =======================================================================
      # IronBank::Loans::Request::Service — a failure from a nested group
      # =======================================================================
      #
      # Features exercised:
      #   - A short code found two groups up: :declined is
      #     iron_bank.loans.declined
      #   - A message that comes from I18n, interpolated with the failure's data
      #   - `message:` given to `failure`, which wins over every other source
      #   - A code with no message anywhere, which reads as its kind in words
      #   - A `failure:` schema on the service, checked alongside the catalog
      #     entry's data schema
      #
      # -----------------------------------------------------------------------
      # How a short code is found
      # -----------------------------------------------------------------------
      #
      # This service's namespace is IronBank::Loans::Request. `:declined` is
      # looked up from there outwards, the way Ruby looks up a constant:
      #
      #     iron_bank.loans.request.declined
      #     iron_bank.loans.declined          <- found
      #     iron_bank.declined
      #     declined
      #
      # `:frozen` is found one step further out, at iron_bank.frozen.
      #
      # -----------------------------------------------------------------------
      # Two schemas for one failure
      # -----------------------------------------------------------------------
      #
      # The catalog entry for iron_bank.loans.declined says its data has an
      # `amount`. That holds wherever the code is used. This service adds a
      # contract of its own with `schema failure:`: whatever it fails with,
      # the data names the `house`. A failure's data is checked against both,
      # and breaking either raises Servus::InvalidResultError.
      #
      # Failures that carry no data, such as a guard's or a rescue_from's, are
      # not held to the service's failure schema.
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
              lent: Servus::Schema.ref("core", "$defs", "gold_dragons")
            }
          },
          failure: {
            type: "object",
            required: %w[house],
            properties: {
              house: { "type" => "string", "example" => "Stark" }
            }
          }
        )

        lazily :house, finds: House

        def initialize(house:, amount:, plea: nil)
          @house = house
          @amount = amount
          @plea = plea
        end

        def call
          return failure(:frozen, data: { house: house.name }) if house.attainted?
          return declined if @amount > LIMIT

          success(house: house.name, lent: @amount)
        end

        private

        # Without a plea, the message is the one in config/locales/en.yml:
        # the catalog entry has none, and I18n is asked before the catalog
        # anyway. A plea gets an answer written here, and `message:` wins over
        # both.
        def declined
          return failure(:declined, data: refusal) unless @plea

          failure(:declined, data: refusal, message: "The Iron Bank is unmoved by '#{@plea}'")
        end

        def refusal
          { house: house.name, amount: @amount }
        end
      end
    end
  end
end
