# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# GET /citadel/records/:house_id — a different envelope for declines
# =============================================================================
#
# Features exercised:
#   - on.decline matching a kind
#   - on.decline with no name, matching every other decline
#   - A message the catalog holds in more than one locale
#   - A decline answered with the status its catalog entry's kind gives it
#
# -----------------------------------------------------------------------------
# The point of this file
# -----------------------------------------------------------------------------
#
# The transfers controller leaves most declines to ApiController, which
# renders `{ reason: { ... } }`. This one answers every decline itself, in a
# JSON:API-shaped `{ errors: [{ code:, detail:, status: }] }`.
#
# Not one service changed. The wire format is the controller's decision, and
# the services keep deciding only why they declined.
RSpec.describe "GET /citadel/records/:house_id" do
  let(:house) { create(:house) }

  describe "a completed consultation" do
    let!(:vault) { create(:vault, house: house, gold_dragons: 500) }

    before { get "/citadel/records/#{house.id}" }

    it "responds 200" do
      expect(response).to have_http_status(:ok)
    end

    # This service declares no result schema, so its shape is not validated.
    # The nesting still survives serialization intact.
    it "returns nested records" do
      records = response.parsed_body["records"]

      expect(records.dig("house", "name")).to eq(house.name)
      expect(records.dig("house", "vault", "gold_dragons")).to eq(500)
    end
  end

  describe "a sealed vault" do
    # The service declines with citadel.vault_sealed. Its kind is conflict, so the status is 409: the
    # controller reads it from the catalog and never names it.
    let!(:vault) { create(:vault, house: house, sealed: true) }

    before { get "/citadel/records/#{house.id}" }

    it "responds 409" do
      expect(response).to have_http_status(:conflict)
    end

    it "renders this controller's envelope rather than ApiController's" do
      body = response.parsed_body

      expect(body).to have_key("errors")
      expect(body).not_to have_key("reason")

      error = body["errors"].first
      expect(error["code"]).to eq("citadel.vault_sealed")
      expect(error["detail"]).to eq("The vault is sealed; records cannot be consulted")
      expect(error["status"]).to eq("409")
    end

    # The catalog holds the English message and config/locales/es.yml the
    # Spanish one. The message is resolved when it is read, in the locale of
    # whoever reads it.
    it "speaks the reader's language" do
      I18n.with_locale(:es) { get "/citadel/records/#{house.id}" }

      expect(response.parsed_body["errors"].first["detail"])
        .to eq("La bóveda está sellada; no se pueden consultar los registros")
    end
  end

  describe "a house that is not there" do
    before { get "/citadel/records/999999" }

    # on.decline(kind: :not_found) matches the kind, so it catches :record_not_found
    # and would catch any other not_found code. It comes before the catch-all.
    it "is answered by the handler for its kind" do
      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
    end
  end

  describe "a forbidden decline" do
    # citadel.stacks_forbidden is of the forbidden kind in the catalog. The
    # catch-all handler renders its code and takes the status from its kind.
    before do
      create(:vault, house: house)
      get "/citadel/records/#{house.id}", params: { depth: "forbidden" }
    end

    it "is answered from its kind" do
      error = response.parsed_body["errors"].first

      expect(response).to have_http_status(:forbidden)
      expect(error["code"]).to eq("citadel.stacks_forbidden")
      expect(error["detail"]).to eq("The forbidden stacks are closed")
    end
  end
end
