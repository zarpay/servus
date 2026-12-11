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
#   - What `schema` refuses: a nil schema, an unknown kind
RSpec.describe "the schema macro" do
  # `schema_for(kind)` is the only reader. There is no `arguments_schema`
  # and the like.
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

  describe "schema_for" do
    it "is the only reader: there is none per kind" do
      service = Ledger::StreamEntries::Service

      expect(service.schema_for(:stream)).to be_present
      expect(service).not_to respond_to(:arguments_schema)
      expect(service).not_to respond_to(:stream_schema)
    end

    it "takes a String as well" do
      expect(Treasury::OpenVault::Service.schema_for("result"))
        .to eq(Treasury::OpenVault::Service.schema_for(:result))
        .and be_present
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
      expect(Citadel::ArchiveService.schema_for(:arguments)).to be_present
      expect(Citadel::ArchiveService.schema_for(:result)).to be_present
    end
  end

  describe "what schema refuses" do
    # A nil is nearly always a lookup that declined, so it is not read as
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
