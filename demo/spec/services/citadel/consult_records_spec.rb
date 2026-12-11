# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Citadel::ConsultRecords — reading a response's data
# =============================================================================
#
# Features exercised:
#   - A service with no result schema
#   - Response#data as a DataObject: method access at every depth
#   - decline with a full catalog code, whose entry gives the kind and message
RSpec.describe Citadel::ConsultRecords::Service do
  let(:house) { create(:house, name: "Stark") }

  describe "the data of a completed call" do
    subject(:data) { described_class.call(house_id: house.id, depth: "full").data }

    before do
      create(:vault, house: house, gold_dragons: 700)
      create(:raven, house: house, message: "Winter is coming")
    end

    it "reads a key as a method" do
      expect(data.depth).to eq("full")
    end

    it "reads nested hashes the same way" do
      expect(data.house.vault.gold_dragons).to eq(700)
    end

    it "wraps the hashes inside an array" do
      expect(data.house.ravens.first.message).to eq("Winter is coming")
    end

    it "still answers as the Hash it wraps" do
      expect(data[:depth]).to eq("full")
      expect(data.keys).to eq(%i[house consulted_at depth])
      expect(data.to_h.dig(:house, :name)).to eq("Stark")
    end

    it "knows which keys it has" do
      expect(data).to respond_to(:house)
      expect(data).not_to respond_to(:maester)
    end

    it "raises NoMethodError for a key it does not have" do
      expect { data.maester }.to raise_error(NoMethodError)
    end
  end

  # No result schema is declared, and `require_service_result_schema` is off,
  # so whatever the service returns is the result.
  it "has no result schema" do
    expect(described_class.schema_for(:result)).to be_nil
    expect(described_class.call(house_id: house.id)).to be_completed
  end

  describe "the declines" do
    # The service names the full code of the catalog entry.
    it "declines with citadel.vault_sealed for a sealed vault" do
      create(:vault, :sealed, house: house)

      result = described_class.call(house_id: house.id)

      expect(result).to be_declined(:"citadel.vault_sealed")
      expect(result.data).to be_nil
    end

    # Every decline names a catalog code. The kind and the message come from
    # the entry.
    it "declines with citadel.stacks_forbidden for the forbidden stacks" do
      reason = described_class.call(house_id: house.id, depth: "forbidden").reason

      expect(reason.code).to eq(:"citadel.stacks_forbidden")
      expect(reason.kind).to eq(:forbidden)
      expect(reason.message).to eq("The forbidden stacks are closed")
    end

    it "declines with :record_not_found for a house that does not exist" do
      expect(described_class.call(house_id: 999_999)).to be_declined(:record_not_found)
    end
  end
end
