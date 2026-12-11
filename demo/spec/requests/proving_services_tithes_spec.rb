# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# POST /proving/services/tithes — a composed service, in a transaction, over HTTP
# =============================================================================
#
# Features exercised:
#   - CollectTithes (which calls PayTithe once per vault) from a real route
#   - A decline passed through by the composing service, handled by
#     `on.decline` with a group (`proving_services.tithe`)
#   - A decline the action does not handle, answered by ApiController's
#     `rescue_from Servus::Error` with the status of its kind
#   - `error!` in the called service, answered the same way, every write
#     rolled back
#   - Arguments that break the schema: a 422
RSpec.describe "Proving::Services tithes" do
  let(:stark) { create(:vault, house: create(:house, name: "Stark"), gold_dragons: 100) }
  let(:tully) { create(:vault, house: create(:house, name: "Tully"), gold_dragons: 300) }
  let(:crown) { create(:vault, gold_dragons: 1_000) }

  def collect(vaults: [stark.id, tully.id], tithe: 50, crown_vault: crown.id)
    post "/proving/services/tithes", params: { vaults: vaults, crown_vault: crown_vault, tithe: tithe }, as: :json
  end

  def balances
    [stark, tully, crown].map { |vault| vault.reload.gold_dragons }
  end

  it "collects every tithe" do
    collect

    expect(response).to have_http_status(:created)
    expect(response.parsed_body["collected"]).to eq("paid" => 2, "total" => 100, "crown_balance" => 1_100)
    expect(balances).to eq([50, 250, 1_100])
  end

  describe "a sealed vault" do
    before { tully.update!(sealed: true) }

    it "is handled by the action's on.decline for the group" do
      collect

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["refused"]).to eq(
        "code" => "proving_services.tithe.vault_sealed",
        "kind" => "conflict",
        "message" => "The vault of House Tully is sealed; no tithe can leave it",
        "data" => { "house" => "Tully" }
      )
    end

    it "takes no tithe from any vault" do
      collect

      expect(balances).to eq([100, 300, 1_000])
    end
  end

  describe "a vault that cannot pay" do
    it "is a decline the action does not handle, answered with its kind's status" do
      collect(tithe: 200)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("reason", "code")).to eq("record_invalid")
      expect(response.parsed_body.dig("reason", "data")).to eq("errors" => ["Gold dragons must be greater than or equal to 0"])
    end

    it "rolls back the tithe the other vault already paid" do
      collect(vaults: [tully.id, stark.id], tithe: 200)

      expect(balances).to eq([100, 300, 1_000])
    end
  end

  describe "a crown vault found sealed (error! in PayTithe)" do
    before { crown.update!(sealed: true) }

    it "is answered with a 500, the status of its kind" do
      collect

      expect(response).to have_http_status(:internal_server_error)
      expect(response.parsed_body.dig("reason", "code")).to eq("proving_services.tithe.crown_vault_sealed")
      expect(response.parsed_body.dig("reason", "message")).to eq("The crown's vault is sealed; the tithe was not taken")
    end

    it "takes no tithe from any vault" do
      collect

      expect(balances).to eq([100, 300, 1_000])
      expect(LedgerEntry.count).to eq(0)
    end
  end

  it "answers a missing vault with a 404" do
    collect(crown_vault: crown.id + 1_000)

    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body.dig("reason", "code")).to eq("record_not_found")
  end

  # Nothing in the controller checks the tithe. The schema's `$ref` with a
  # `minimum` beside it does, and Rails is told InvalidArgumentsError is a 422.
  it "answers arguments that break the schema with a 422, writing nothing" do
    collect(tithe: 0)

    expect(response).to have_http_status(:unprocessable_content)
    expect(balances).to eq([100, 300, 1_000])
  end

  # An unpermitted parameter never reaches the service, so it cannot be
  # refused as an unknown argument.
  it "drops a parameter the action does not permit" do
    post "/proving/services/tithes", params: { vaults: [stark.id], crown_vault: crown.id, tithe: 10, dragons: 3 }, as: :json

    expect(response).to have_http_status(:created)
  end
end
