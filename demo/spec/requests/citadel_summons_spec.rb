# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# POST /citadel/houses/:house_id/summons — two services, one after the other
# =============================================================================
#
# Features exercised:
#   - call_service without a block, returning the data of a completed call
#   - call_service without a block, raising a decline as Servus::Error
#   - A second call_service, with on.complete, run only after the first completed
#
# -----------------------------------------------------------------------------
# One service after another
# -----------------------------------------------------------------------------
#
# The action consults a house's records and then summons the maester. The
# first call_service has no block: it returns the data of a completed call, and
# raises Servus::Error for a decline, so the second call is never reached.
RSpec.describe "POST /citadel/houses/:house_id/summons" do
  let(:house) { create(:house) }

  describe "when the whole chain completes" do
    before { create(:vault, house: house) }

    # SummonMaester returns complete(nil), so on.complete answers with a status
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

  describe "when the first service declines" do
    before { create(:vault, house: house, sealed: true) }

    # The first call_service raised, so the action stopped there.
    it "never runs the second" do
      expect { post "/citadel/houses/#{house.id}/summons" }.not_to change(Raven, :count)
    end

    # call_service with no block raises Servus::Error, and ApiController
    # answers it as it answers any decline an action did not handle.
    it "raises the first service's decline" do
      post "/citadel/houses/#{house.id}/summons"

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body.dig("reason", "code")).to eq("citadel.vault_sealed")
    end
  end
end
