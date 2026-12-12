# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# The `schema` macro — every form
# =============================================================================
#
# Features exercised:
#   - The four kinds: arguments, result, decline, stream
#   - Several kinds in one call, and one kind per call
#   - `schema_for`, the one reader
#   - Symbol and String keys read alike
#
# spec/schemas/declaration_spec.rb covers what `schema` and `schema_for`
# refuse.
RSpec.describe "the schema macro" do
  # `schema_for(kind)` is the one reader.
  describe "the readers" do
    it "reads an arguments and a result schema" do
      expect(Treasury::OpenVault::Service.schema_for(:arguments)[:required]).to eq(%w[house])
      expect(Treasury::OpenVault::Service.schema_for(:result)[:required]).to include("vault_id")
    end

    it "reads a decline schema" do
      expect(IronBank::Loans::Request::Service.schema_for(:decline)[:type]).to eq("object")
    end

    it "reads a stream schema" do
      expect(Ledger::StreamEntries::Service.schema_for(:stream)[:type]).to eq("object")
    end

    it "is nil for a kind the service did not declare" do
      expect(Ledger::SealVault::Service.schema_for(:result)).to be_nil
      expect(Ledger::SealVault::Service.schema_for(:decline)).to be_nil
      expect(Ledger::SealVault::Service.schema_for(:stream)).to be_nil
    end

    # A schema is stored with indifferent access, however it was written.
    it "reads Symbol and String keys alike" do
      schema = Ledger::SealVault::Service.schema_for(:arguments)

      expect(schema["required"]).to eq(schema[:required])
      expect(schema.dig(:properties, :witnesses, :type)).to eq("array")
    end
  end

  describe "one kind per call" do
    # Citadel::ArchiveService calls `schema` twice. The second call adds to
    # the first.
    it "keeps the kinds declared by earlier calls" do
      expect(Citadel::ArchiveService.schema_for(:arguments)).to be_present
      expect(Citadel::ArchiveService.schema_for(:result)).to be_present
    end
  end
end
