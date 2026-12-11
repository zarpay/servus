# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# POST /ledger/vaults/:vault_id/postings — what a handler returns and ends
# =============================================================================
#
# Features exercised:
#   - call_service returning the value of on.complete
#   - call_service returning the value of a decline handler that did not render
#   - A handler that renders ending the action
#   - after_action running all the same
#   - An optional step's other declines still being raised
#
# -----------------------------------------------------------------------------
# The action under test
# -----------------------------------------------------------------------------
#
# It records an entry, then reads the vault's balance to report alongside it.
# The first step must work. The second is optional for one decline only: a
# sealed vault, whose balance is reported as null.
RSpec.describe "POST /ledger/vaults/:vault_id/postings" do
  let(:house) { create(:house) }
  let!(:vault) { create(:vault, house: house, gold_dragons: 700) }

  def post_entry(amount: 50, house_id: house.id)
    post "/ledger/vaults/#{vault.id}/postings",
         params: { direction: "debit", amount: amount, house_id: house_id },
         as: :json
  end

  describe "when both steps complete" do
    before { post_entry }

    it "responds 201" do
      expect(response).to have_http_status(:created)
    end

    # on.complete(&:entry) returned one part of the data, and that is what
    # call_service handed back to the action.
    it "renders the value on.complete returned" do
      expect(response.parsed_body["entry"]).to include("direction" => "debit", "amount" => 50)
    end

    it "renders the value of the second step" do
      expect(response.parsed_body["balance"]).to eq(700)
    end
  end

  describe "when the optional step declines with the decline it allows" do
    # on.decline(:"citadel.vault_sealed") { nil } does not render. Its value comes back
    # from call_service and the action carries on to its own render.
    before do
      vault.update!(sealed: true)
      post_entry
    end

    it "still completes" do
      expect(response).to have_http_status(:created)
      expect(response.parsed_body["entry"]).to include("amount" => 50)
    end

    it "uses the handler's value in place of the data" do
      expect(response.parsed_body.fetch("balance")).to be_nil
    end
  end

  describe "when the optional step declines with any other decline" do
    # Optional means optional for the declines it names. A house that is not
    # there has no handler, so it is raised and ApiController answers.
    before { post_entry(house_id: 999_999) }

    it "is raised like any unhandled decline" do
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("reason", "code")).to eq("record_not_found")
    end
  end

  describe "when a handler renders" do
    # An amount of zero passes the schema and declines the model, which the
    # service turns into ledger.invalid_entry. on.decline(:"ledger.invalid_entry")
    # matches its code and renders.
    it "answers with what the handler rendered" do
      post_entry(amount: 0)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("reason", "code")).to eq("ledger.invalid_entry")
    end

    # The render ended the action. The balance is read after call_service, so
    # the service that reads it is never called.
    it "runs nothing after call_service" do
      expect(Citadel::ConsultRecords::Service).not_to receive(:call)

      post_entry(amount: 0)
    end

    # Ending the action is not skipping the callbacks around it.
    it "still runs after_action" do
      post_entry(amount: 0)

      expect(response.headers["X-Ledger-Vault"]).to eq(vault.id.to_s)
    end
  end
end
