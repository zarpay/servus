# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# POST /citadel/houses/:house_id/summons — handle_response
# =============================================================================
#
# Features exercised:
#   - Response#then, running the next service only after a success
#   - handle_response with on.success
#   - handle_response raising a failure it has no handler for
#
# -----------------------------------------------------------------------------
# A response the action built itself
# -----------------------------------------------------------------------------
#
# The action consults a house's records and then summons the maester, chained
# with `then`. It hands the result to handle_response, which treats it exactly
# as call_service treats the response of the service it calls.
RSpec.describe "POST /citadel/houses/:house_id/summons" do
  let(:house) { create(:house) }

  describe "when the whole chain succeeds" do
    before { create(:vault, house: house) }

    # SummonMaester returns success(nil), so on.success answers with a status
    # and no body.
    it "responds 202 with no body" do
      post "/citadel/houses/#{house.id}/summons"

      expect(response).to have_http_status(:accepted)
      expect(response.body).to be_empty
    end

    it "ran the second service" do
      expect { post "/citadel/houses/#{house.id}/summons" }.to change(Raven, :count).by(1)

      expect(Raven.last.message).to include("The maester is summoned to #{house.name}")
    end
  end

  describe "when the first service fails" do
    before { create(:vault, house: house, sealed: true) }

    # `then` passes a failure through without running its block.
    it "never runs the second" do
      expect { post "/citadel/houses/#{house.id}/summons" }.not_to change(Raven, :count)
    end

    # handle_response has no handler for it, so it raises Servus::Failure and
    # ApiController answers, as it would after call_service.
    it "raises the first service's failure" do
      post "/citadel/houses/#{house.id}/summons"

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body.dig("error", "code")).to eq("citadel.vault_sealed")
    end
  end
end
