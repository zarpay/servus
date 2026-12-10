# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Treasury::OpenVault — guards, plain failures and an optional lazy resolver
# =============================================================================
#
# Features exercised:
#   - `schema(arguments:, result:)` declared in one call
#   - `lazily` by id, a record passed straight through, and `optional: true`
#   - Guard.enforce! from `call`, and from a private method
#   - `failure` from `call` and from a private method, with the catalog codes
#     treasury.house_attainted, treasury.vault_exists,
#     treasury.sponsor_unknown and treasury.sponsor_without_vault
#   - A guard whose catalog message is translated in a locale file
RSpec.describe Treasury::OpenVault::Service do
  let(:house) { create(:house, name: "Stark") }

  describe "the happy path" do
    it "opens an empty vault for a house given by id" do
      result = described_class.call(house: house.id)

      expect(result).to be_service_success
      expect(result.data.gold_dragons).to eq(0)
      expect(house.reload.vault.id).to eq(result.data.vault_id)
    end

    # `lazily` returns a record it is handed without a query.
    it "takes the House itself as readily as its id" do
      expect(described_class.call(house: house)).to be_service_success
    end
  end

  describe "the optional sponsor" do
    # `optional: true` turns a nil argument into nil, where a required
    # resolver raises.
    it "is nil when none is named" do
      expect(described_class.call(house: house).data.sponsored_by).to be_nil
    end

    # It also looks up with find_by, so a name nobody bears is nil too.
    it "is nil when the name matches no house" do
      expect(described_class.call(house: house, sponsor: "Reyne").data.sponsored_by).to be_nil
    end

    it "is found by name" do
      create(:house, :with_vault, name: "Tully")

      result = described_class.call(house: house, sponsor: "Tully", opening_balance: 50)

      expect(result.data.to_h).to include(gold_dragons: 50, sponsored_by: "Tully")
    end
  end

  describe "Citadel::RecordedSigilGuard.enforce!" do
    it "ends the service for a house with no sigil" do
      result = described_class.call(house: create(:house, :unmarked))

      expect(result).to be_service_failure(:"citadel.sigil_unrecorded")
      expect(Vault.count).to eq(0)
    end
  end

  describe "LoyalHouseGuard.enforce!" do
    it "ends the service for a rebellious house" do
      result = described_class.call(house: create(:house, :rebellious))

      expect(result).to be_service_failure(:disloyal_house, kind: :forbidden)
    end
  end

  # The checks only this service makes are a `failure` each, with a code of
  # their own in config/servus/errors/treasury.yml.
  describe "failure in call" do
    it "ends the service for an attainted house" do
      result = described_class.call(house: create(:house, :attainted, name: "Reyne"))

      expect(result).to be_service_failure(:"treasury.house_attainted", kind: :attainted)
        .with_data(name: "Reyne")
    end

    it "ends the service for a house that already has a vault, with treasury.vault_exists" do
      house = create(:house, :with_vault, name: "Arryn")

      result = described_class.call(house: house)

      expect(result).to be_service_failure(:"treasury.vault_exists", kind: :conflict)
        .with_message("House Arryn already has a vault")
        .with_data(name: "Arryn")
      expect(Vault.where(house: house).count).to eq(1)
    end
  end

  # vouch_for_balance! is private. Its failures end the service from there;
  # `call` does not look at what it returns.
  describe "failure in a private method" do
    it "ends the service for an opening balance with no sponsor, with treasury.sponsor_unknown" do
      result = described_class.call(house: house, opening_balance: 50)

      expect(result).to be_service_failure(:"treasury.sponsor_unknown", kind: :not_found)
        .with_message("No house of that name can sponsor the opening balance")
      expect(house.reload.vault).to be_nil
    end

    # A name nobody bears resolves to nil, so it is unknown too.
    it "is treasury.sponsor_unknown for a sponsor name no house bears" do
      result = described_class.call(house: house, sponsor: "Reyne", opening_balance: 50)

      expect(result).to be_service_failure(:"treasury.sponsor_unknown")
    end

    it "ends the service for a sponsor with no vault of its own, with treasury.sponsor_without_vault" do
      create(:house, name: "Frey")

      result = described_class.call(house: house, sponsor: "Frey", opening_balance: 50)

      expect(result).to be_service_failure(:"treasury.sponsor_without_vault", kind: :unprocessable)
        .with_message("House Frey has no vault to cover an opening balance")
        .with_data(sponsor: "Frey")
    end
  end

  # A guard enforced from the private method, after the two failures above.
  describe "SponsorCanCoverGuard.enforce! from a private method" do
    subject(:result) { described_class.call(house: house, sponsor: "Tully", opening_balance: 5_000) }

    before { create(:house, :with_vault, name: "Tully") }

    it "ends the service with the code the guard gives failure" do
      expect(result).to be_service_failure(:"treasury.sponsor_cannot_cover")
      expect(house.reload.vault).to be_nil
    end

    # The message is the catalog entry's, filled with the data the guard
    # gives `failure`. config/locales/es.yml translates it, and the
    # reader's locale picks.
    it "speaks the current locale" do
      expect(result.error.message).to eq("House Tully cannot cover an opening balance of 5000 dragons")
    end

    it "speaks Spanish when asked" do
      message = I18n.with_locale(:es) { result.error.message }

      expect(message).to eq("La Casa Tully no puede cubrir un saldo inicial de 5000 dragones")
    end
  end

  describe "the schemas" do
    it "declared both in one call to schema" do
      expect(described_class.schema_for(:arguments)[:required]).to eq(%w[house])
      expect(described_class.schema_for(:result)[:required]).to eq(%w[vault_id gold_dragons sponsored_by])
    end

    it "refuses a sponsor that is not a name" do
      expect { described_class.call(house: house.id, sponsor: 7) }
        .to raise_error(Servus::InvalidArgumentsError)
    end
  end
end
