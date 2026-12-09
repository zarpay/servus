# frozen_string_literal: true

module IronBank
  module Terms
    # =========================================================================
    # IronBank::Terms::Service — a service that takes no arguments
    # =========================================================================
    #
    # Features exercised:
    #   - `.call` with no arguments, and no `initialize`
    #   - An arguments schema that says so
    #
    # This app sets `config.require_service_arguments_schema`, so even a
    # service with nothing to take declares its arguments. The schema is the
    # honest one: an object with no properties allowed.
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
            limit: Servus::Schema.ref("core", "$defs", "gold_dragons"),
            lender: { "type" => "string", "example" => "Iron Bank of Braavos" }
          }
        }
      )

      def call
        success(limit: IronBank::Loans::Request::Service::LIMIT, lender: "Iron Bank of Braavos")
      end
    end
  end
end
