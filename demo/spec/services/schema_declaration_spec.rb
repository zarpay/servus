# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# The `schema` macro — every form
# =============================================================================
#
# Features exercised:
#   - The four kinds: arguments, result, failure, stream
#   - Several kinds in one call, and one kind per call
#   - The `*_schema` readers and `schema_for`
#   - Symbol and String keys read alike
#   - What `schema` refuses: a nil schema, an unknown kind
RSpec.describe "the schema macro" do
  describe "the readers" do
    it "reads an arguments and a result schema" do
      expect(Treasury::OpenVault::Service.arguments_schema[:required]).to eq(%w[house])
      expect(Treasury::OpenVault::Service.result_schema[:required]).to include("vault_id")
    end

    it "reads a failure schema" do
      expect(IronBank::Loans::Request::Service.failure_schema[:type]).to eq("object")
    end

    it "reads a stream schema" do
      expect(Ledger::StreamEntries::Service.stream_schema[:type]).to eq("object")
    end

    it "is nil for a kind the service did not declare" do
      expect(Ledger::SealVault::Service.result_schema).to be_nil
      expect(Ledger::SealVault::Service.failure_schema).to be_nil
      expect(Ledger::SealVault::Service.stream_schema).to be_nil
    end

    # A schema is stored with indifferent access, however it was written.
    it "reads Symbol and String keys alike" do
      schema = Ledger::SealVault::Service.arguments_schema

      expect(schema["required"]).to eq(schema[:required])
      expect(schema.dig(:properties, :witnesses, :type)).to eq("array")
    end
  end

  describe "schema_for" do
    it "reads the same schema by name" do
      service = Ledger::StreamEntries::Service

      expect(service.schema_for(:arguments)).to eq(service.arguments_schema)
      expect(service.schema_for(:stream)).to eq(service.stream_schema)
    end

    it "takes a String as well" do
      expect(Treasury::OpenVault::Service.schema_for("result"))
        .to eq(Treasury::OpenVault::Service.result_schema)
    end

    it "raises for a kind that does not exist" do
      expect { Treasury::OpenVault::Service.schema_for(:payload) }
        .to raise_error(ArgumentError, /unknown schema type "payload"/)
    end
  end

  describe "one kind per call" do
    # Citadel::ArchiveService calls `schema` twice. The second call adds to
    # the first.
    it "keeps the kinds declared by earlier calls" do
      expect(Citadel::ArchiveService.arguments_schema).to be_present
      expect(Citadel::ArchiveService.result_schema).to be_present
    end
  end

  describe "what schema refuses" do
    # A nil is nearly always a lookup that failed, so it is not read as
    # "no schema".
    it "raises for a nil schema" do
      expect { Class.new(ApplicationService) { schema result: nil } }
        .to raise_error(ArgumentError, /declared a nil result schema/)
    end

    it "raises for a kind it does not know" do
      expect { Class.new(ApplicationService) { schema payload: { type: "object" } } }
        .to raise_error(ArgumentError, /unknown schema kind :payload/)
    end
  end
end
