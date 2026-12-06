# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# lazily — every option
# =============================================================================
#
# Features exercised:
#   - `finds:` alone (by id), `by:`, `optional: true`, and an Array
#   - The `lazy_resolvers` reader
#   - A required argument that is nil
#   - Resolving once per call
#
# Each form is used by a service in this app. The examples name which.
RSpec.describe "lazily" do
  let(:house) { create(:house, name: "Stark") }

  describe "lazy_resolvers" do
    # What a service declared, for anything that wants to read it back.
    it "lists what a service resolves and how" do
      expect(Treasury::OpenVault::Service.lazy_resolvers).to eq(
        house: { klass: House, by: :id, optional: false },
        sponsor: { klass: House, by: :name, optional: true }
      )
    end

    it "is empty for a service that resolves nothing" do
      expect(Citadel::ConsultRecords::Service.lazy_resolvers).to eq({})
    end
  end

  describe "finds: alone" do
    it "looks the record up by id" do
      expect(Citadel::CountRavens::Service.call(house: house.id).data.house).to eq("Stark")
    end

    it "passes a record through" do
      expect(Citadel::CountRavens::Service.call(house: house).data.house).to eq("Stark")
    end

    it "fails as :record_not_found for an id that does not exist" do
      result = Citadel::CountRavens::Service.call(house: 0)

      expect(result).to be_service_failure(:record_not_found)
      expect(result.error.cause).to be_a(ActiveRecord::RecordNotFound)
    end

    # There is no id to look up, so `lazily` raises its own error.
    # Citadel::ArchiveService maps it to the same failure.
    it "fails as :record_not_found for nil" do
      result = Citadel::CountRavens::Service.call(house: nil)

      expect(result).to be_service_failure(:record_not_found)
      expect(result.error.cause).to be_a(Servus::Extensions::Lazily::Errors::NotFoundError)
      expect(result.error.cause.message).to eq("Couldn't find House (house was nil)")
    end
  end

  describe "a required argument that is nil" do
    # Without a rescue_from for it, the error reaches the caller.
    it "raises NotFoundError" do
      expect { Ledger::SealVault::Service.call(vault: nil, witnesses: []) }
        .to raise_error(Servus::Extensions::Lazily::Errors::NotFoundError, "Couldn't find Vault (vault was nil)")
    end
  end

  describe "by:" do
    it "looks the record up by that column" do
      create(:house, :with_vault, name: "Tully")

      result = Treasury::OpenVault::Service.call(house: house, sponsor: "Tully")

      expect(result.data.sponsored_by).to eq("Tully")
    end
  end

  describe "optional: true" do
    it "resolves nil to nil" do
      expect(Treasury::OpenVault::Service.call(house: house).data.sponsored_by).to be_nil
    end

    it "resolves a value that matches nothing to nil" do
      result = Treasury::OpenVault::Service.call(house: house, sponsor: "Reyne")

      expect(result).to be_service_success
      expect(result.data.sponsored_by).to be_nil
    end
  end

  describe "an Array" do
    let(:vault) { create(:vault, house: house) }

    before { %w[Tyrell Martell].each { |name| create(:house, name: name) } }

    # An Array becomes a `where`, so names that match nothing are left out.
    it "resolves to the records that match" do
      result = Ledger::SealVault::Service.call(vault: vault, witnesses: %w[Tyrell Martell Nobody])

      expect(result).to be_service_success
    end

    it "is empty when none match" do
      result = Ledger::SealVault::Service.call(vault: vault, witnesses: %w[Nobody])

      expect(result.error.message).to eq("Needs 2 witnesses, has 0")
    end
  end

  describe "resolving once" do
    # Citadel::AssessStanding reads `house` eight times. It is found once.
    it "queries for the record a single time per call" do
      house

      finds = []
      counter = ->(*, payload) { finds << payload[:sql] if payload[:sql].include?('FROM "houses"') }

      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
        Citadel::AssessStanding::Service.call(house: house.id)
      end

      expect(finds.size).to eq(1)
    end
  end
end
