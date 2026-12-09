# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Treasury::OpenVault — halting guards and an optional lazy resolver
# =============================================================================
#
# Features exercised:
#   - `schema(arguments:, result:)` declared in one call
#   - `lazily` by id, a record passed straight through, and `optional: true`
#   - enforce_presence! with several values
#   - enforce_falsey! and enforce_truthy! with an array of attributes
#   - A custom guard whose catalog message is translated in a locale file
#   - A custom guard beside a built-in one in the same service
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

  describe "enforce_presence!" do
    # Every value given must be present. The message names the first that is not.
    it "halts for a house with no sigil" do
      result = described_class.call(house: create(:house, :unmarked))

      expect(result).to be_service_failure(:"servus.guards.presence").from_guard
      expect(result.error.message).to include("sigil")
    end

    it "halts an opening balance with no sponsor to vouch for it" do
      result = described_class.call(house: house, opening_balance: 50)

      expect(result).to be_service_failure(:"servus.guards.presence").from_guard
      expect(result.error.message).to include("sponsor")
    end
  end

  describe "enforce_loyal_house!" do
    it "halts for a rebellious house" do
      result = described_class.call(house: create(:house, :rebellious))

      expect(result).to be_service_failure(:disloyal_house).from_guard
    end
  end

  describe "enforce_falsey! with an array" do
    # Every attribute listed must be falsey.
    it "halts for an attainted house" do
      result = described_class.call(house: create(:house, :attainted))

      expect(result).to be_service_failure(:"servus.guards.falsey").from_guard
      expect(result.error.message).to include("attainted")
    end

    it "halts for a house that already has a vault" do
      result = described_class.call(house: create(:house, :with_vault))

      expect(result).to be_service_failure(:"servus.guards.falsey").from_guard
      expect(result.error.message).to include("vault")
    end
  end

  describe "enforce_truthy! with an array" do
    # Every attribute listed must be truthy. This sponsor has no vault.
    it "halts for a sponsor with no vault of its own" do
      create(:house, name: "Frey")

      result = described_class.call(house: house, sponsor: "Frey", opening_balance: 50)

      expect(result).to be_service_failure(:"servus.guards.truthy").from_guard
      expect(result.error.message).to include("vault")
    end
  end

  describe "enforce_sponsor_can_cover!" do
    subject(:result) { described_class.call(house: house, sponsor: "Tully", opening_balance: 5_000) }

    before { create(:house, :with_vault, name: "Tully") }

    it "halts with the code the guard declares" do
      expect(result).to be_service_failure(:"treasury.sponsor_cannot_cover").from_guard
      expect(house.reload.vault).to be_nil
    end

    # The message is the catalog entry's, filled with the data the guard's
    # `error` block returns. config/locales/es.yml translates it, and the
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
