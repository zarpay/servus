# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Ledger::SealVault — every way a guard can describe its failure
# =============================================================================
#
# Features exercised:
#   - `success` with no data
#   - `lazily` with an array, looked up by a column other than id
#   - enforce_truthy! with one attribute, enforce_state! with one value
#   - A namespaced guard that names its code by its last segment
#   - A guard with a plain String message and no `error`
#   - A guard with a Proc message and no `error`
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

    # `error :vault_sealed` in a guard under Ledger:: finds ledger.vault_sealed.
    it "fails with the code from its own namespace" do
      expect(result).to be_service_failure(:"ledger.vault_sealed").from_guard
      expect(result.error.kind).to eq(:conflict)
    end

    # The guard declares no message, so the catalog's is used.
    it "takes its message from the catalog" do
      expect(result.error.message).to eq("The ledger of a sealed vault cannot be read")
    end
  end

  describe "enforce_state! with a single value" do
    it "halts for a house that is not loyal" do
      result = described_class.call(vault: create(:vault, house: create(:house, :neutral)), witnesses: witnesses)

      expect(result).to be_service_failure(:"servus.guards.state").from_guard
      expect(result.error.message).to include("neutral")
    end
  end

  describe "Citadel::RecordedSigilGuard" do
    subject(:result) do
      described_class.call(vault: create(:vault, house: create(:house, :unmarked)), witnesses: witnesses)
    end

    # No `error` declaration: the failure is the kind :unprocessable, and an
    # uncatalogued failure's code is its kind.
    it "fails as :unprocessable" do
      expect(result).to be_service_failure(:unprocessable).from_guard
      expect(result.error.code).to eq(:unprocessable)
    end

    # A String with no data block is used exactly as written.
    it "says what the guard wrote" do
      expect(result.error.message).to eq("The Citadel has no sigil on record for this house")
    end
  end

  describe "QuorumGuard" do
    # The Array of names became `House.where(name: [...])`. Only one of these
    # names belongs to a house.
    subject(:result) { described_class.call(vault: vault, witnesses: %w[Tyrell Nobody]) }

    it "halts short of two witnesses" do
      expect(result).to be_service_failure(:unprocessable).from_guard
      expect(vault.reload).not_to be_sealed
    end

    # A Proc message is evaluated inside the guard, so it reads the kwargs.
    it "builds its message from a Proc" do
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
