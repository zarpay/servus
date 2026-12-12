# frozen_string_literal: true

module IronBank
  module Terms
    # =========================================================================
    # IronBank::Terms::Service — a service that takes no arguments
    # =========================================================================
    #
    # Features exercised:
    #   - `.call` with no arguments
    #   - An arguments schema that says so
    #
    # A service with no arguments schema takes no arguments, so this one
    # could leave it out. It declares one anyway, so the contract is written
    # down beside the result's: an object with no properties allowed.
    #
    # A controller calls it with `call_service(IronBank::Terms::Service)` and
    # nothing more. See IronBank::LoansController.
    class Service < ApplicationService
      schema(
        arguments: { type: "object", additionalProperties: false },
        result: {
          type: "object",
          required: %w[limit lender],
          properties: {
            limit: { "$ref" => "#/core/$defs/gold_dragons" },
            lender: { "type" => "string", "example" => "Iron Bank of Braavos" }
          }
        }
      )

      def call
        complete(limit: IronBank::Loans::Request::Service::LIMIT, lender: "Iron Bank of Braavos")
      end
    end
  end
end
