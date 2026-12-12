# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# POST /treasury/payments — respond_to inside the handlers
# =============================================================================
#
# Features exercised:
#   - on.complete and on.decline answering per format
#   - A decline handler with no branch for the request's format
#   - A custom kind's status, answered by Rails
#
# -----------------------------------------------------------------------------
# One service call, two audiences
# -----------------------------------------------------------------------------
#
# The same action serves a form and an API client. Each handler branches on
# the format with respond_to, as any action would.
#
# The decline handler has a branch for HTML and none for JSON. For a JSON
# request Servus raises the decline, as if the handler had not matched, and
# this controller leaves it to Rails.
RSpec.describe "POST /treasury/payments" do
  let(:house) { create(:house) }
  let(:from_vault) { create(:vault, house: house, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault, gold_dragons: 0) }

  def pay(amount, as:)
    post "/treasury/payments",
         params: { from_vault_id: from_vault.id, to_vault_id: to_vault.id, gold_dragons: amount },
         headers: { "Accept" => Mime[as].to_s }
  end

  describe "a completed call" do
    it "renders a page for the form" do
      pay(250, as: :html)

      expect(response).to have_http_status(:created)
      expect(response.body).to include("250 dragons")
    end

    it "renders JSON for the API client" do
      pay(250, as: :json)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body.dig("payment", "transferred")).to eq(250)
    end
  end

  describe "a decline the handler has a branch for" do
    before { pay(99_999, as: :html) }

    it "renders that branch" do
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Vault holds 1000 dragons, needs 99999")
    end
  end

  describe "a decline the handler has no branch for" do
    # respond_to finds no format.json and raises
    # ActionController::UnknownFormat. Servus reads that as the handler having
    # nothing to say and raises the decline in its place.
    before { pay(99_999, as: :json) }

    # Not the 406 an unknown format would be: the decline's own status.
    it "is answered as the decline, not as an unknown format" do
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "renders none of the handler's page" do
      expect(response.body).not_to include("Refused")
    end
  end

  describe "a decline with no handler at all" do
    # treasury.house_attainted has this app's own kind, `attainted`. Rails has
    # never heard of it, and answers with the 451 the catalog gives it.
    it "is answered by Rails with the status of a custom kind" do
      house.update!(attainted: true)

      pay(10, as: :json)

      expect(response).to have_http_status(451)
    end
  end
end
