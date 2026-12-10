# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Ledger::SealVault — every way a guard can describe its failure
# =============================================================================
#
# Features exercised:
#   - `success` with no data
#   - `lazily` with an array, looked up by a column other than id
#   - Guard.enforce!, four times in `call`, each ending the service
#   - Namespaced guards that name their full catalog code
#   - A guard whose message is its catalog entry's, as written
#   - A guard whose data fills its catalog message
#   - LoyalHouseGuard, enforced here and only checked by Citadel::AssessStanding
RSpec.describe Ledger::SealVault::Service do
  let(:house) { create(:house, name: "Lannister", sigil: "lion") }
  let(:vault) { create(:vault, house: house) }
  let(:witnesses) { %w[Tyrell Martell] }

  before { witnesses.each { |name| create(:house, name: name) } }

  describe "the happy path" do
    subject(:result) { described_class.call(vault: vault.id, witnesses: witnesses) }

    it "seals the vault" do
      expect(result).to be_service_success
      expect(vault.reload).to be_sealed
    end

    # `success` with nothing to say. The response's data is nil.
    it "succeeds with no data" do
      expect(result.data).to be_nil
    end
  end

  describe "Ledger::UnsealedVaultGuard" do
    subject(:result) { described_class.call(vault: create(:vault, :sealed, house: house), witnesses: witnesses) }

    # `failure(:"ledger.vault_sealed")` names the full code. Being under
    # Ledger:: has no bearing on it.
    it "fails with the full code it gives failure" do
      expect(result).to be_service_failure(:"ledger.vault_sealed")
      expect(result.error.kind).to eq(:conflict)
    end

    # A guard has no message of its own: the catalog's is used.
    it "takes its message from the catalog" do
      expect(result.error.message).to eq("The ledger of a sealed vault cannot be read")
    end
  end

  describe "LoyalHouseGuard" do
    # Only a loyal house may seal: a neutral one is refused, as a rebellious
    # one is.
    it "ends the service for a house that is not loyal" do
      house = create(:house, :neutral, name: "Frey")
      result = described_class.call(vault: create(:vault, house: house), witnesses: witnesses)

      expect(result).to be_service_failure(:disloyal_house, kind: :forbidden)
        .with_data(name: "Frey", standing: "neutral")
      expect(result.error.message).to eq("House Frey is neutral; only loyal houses may move gold")
    end
  end

  describe "Citadel::RecordedSigilGuard" do
    subject(:result) do
      described_class.call(vault: create(:vault, house: create(:house, :unmarked)), witnesses: witnesses)
    end

    # `failure(:"citadel.sigil_unrecorded")`, with no data: the failure
    # carries none, and the entry gives its kind.
    it "fails with citadel.sigil_unrecorded, of the unprocessable kind" do
      expect(result).to be_service_failure(:"citadel.sigil_unrecorded")
      expect(result.error.kind).to eq(:unprocessable)
      expect(result.error.data).to be_nil
    end

    # The catalog message has nothing to fill in, so it is used as written.
    it "says what the catalog entry says" do
      expect(result.error.message).to eq("The Citadel has no sigil on record for this house")
    end
  end

  describe "QuorumGuard" do
    # The Array of names became `House.where(name: [...])`. Only one of these
    # names belongs to a house.
    subject(:result) { described_class.call(vault: vault, witnesses: %w[Tyrell Nobody]) }

    it "ends the service short of two witnesses" do
      expect(result).to be_service_failure(:quorum_not_met)
      expect(vault.reload).not_to be_sealed
    end

    # `verify` counts the witnesses it was given, and passes the count to
    # `failure` as data, which fills the catalog message.
    it "fills the catalog message with the data the guard computes" do
      expect(result.error.message).to eq("Needs 2 witnesses, has 1")
    end
  end

  describe "the missing vault" do
    it "is the :record_not_found failure every service shares" do
      result = described_class.call(vault: 0, witnesses: witnesses)

      expect(result).to be_service_failure(:record_not_found)
    end
  end
end
