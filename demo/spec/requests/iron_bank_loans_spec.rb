# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# The Iron Bank's endpoints — what call_service takes
# =============================================================================
#
# Features exercised:
#   - call_service with no params
#   - call_service given ActionController::Parameters, String keys and all
#   - on.failure with several names
#   - The arguments schema answering for parameters nobody checked by hand
RSpec.describe "The Iron Bank" do
  describe "GET /iron_bank/terms" do
    # call_service(IronBank::Terms::Service): the class and nothing else.
    it "calls a service that takes no arguments" do
      get "/iron_bank/terms"

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["terms"]).to eq("limit" => 10_000, "lender" => "Iron Bank of Braavos")
    end
  end

  describe "POST /iron_bank/loans" do
    let(:house) { create(:house) }

    def request_loan(**params)
      post "/iron_bank/loans", params: { house: house.id, **params }, as: :json
    end

    # The action hands over `params.permit(...)` untouched. Its keys are
    # Strings; the service receives keywords.
    it "passes permitted params to the service as keywords" do
      request_loan(amount: 500)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body["loan"]).to eq("house" => house.name, "lent" => 500)
    end

    it "leaves out what was not permitted" do
      request_loan(amount: 500, collateral: "Casterly Rock")

      expect(response).to have_http_status(:created)
    end

    # on.failure(:"iron_bank.loans.declined", :"iron_bank.frozen"): one handler, two codes.
    describe "one handler for several failures" do
      it "runs for the first name" do
        request_loan(amount: 50_000)

        expect(response).to have_http_status(:payment_required)
        expect(response.parsed_body["by"]).to eq("Iron Bank of Braavos")
      end

      it "runs for the second name" do
        house.update!(attainted: true)
        request_loan(amount: 500)

        expect(response).to have_http_status(:payment_required)
        expect(response.parsed_body["by"]).to eq("Iron Bank of Braavos")
      end

      # A missing house is neither, so it is raised and ApiController
      # answers it.
      it "does not run for a failure it does not name" do
        post "/iron_bank/loans", params: { house: 999_999, amount: 500 }, as: :json

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body).not_to have_key("by")
      end
    end

    # Nothing in the controller checks `amount`. The schema does, and Servus
    # tells Rails that Servus::InvalidArgumentsError is a 422.
    it "answers parameters the schema refuses with a 422" do
      request_loan(amount: "a great deal")

      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
