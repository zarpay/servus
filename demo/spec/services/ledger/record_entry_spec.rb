# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Ledger::RecordEntry::Service — lazy resolvers and nested data
# =============================================================================
#
# Features exercised:
#   - lazily resolving an id into a record
#   - lazily passing an already-loaded record straight through
#   - Nested result data read back through DataObject
#   - A decline whose data is validated by its catalog entry and fills its message
RSpec.describe Ledger::RecordEntry::Service do
  let(:vault) { create(:vault) }

  describe "lazy resolution" do
    # The service declares `lazily :vault, finds: Vault`, so it accepts an id
    # and resolves it on first read inside `call`.
    it "resolves an id into the record" do
      result = described_class.call(vault: vault.id, direction: "debit", amount: 10)

      expect(result).to be_completed
      expect(LedgerEntry.last.vault_id).to eq(vault.id)
    end

    # A caller that already holds the record should not pay for a second query.
    # The resolver returns an instance of the target class untouched.
    it "passes an already-loaded record through without querying" do
      expect(Vault).not_to receive(:find)

      result = described_class.call(vault: vault, direction: "credit", amount: 10)

      expect(result).to be_completed
    end

    # Resolution happens inside `call`, i.e. after argument validation. That is
    # why the schema for `vault` is loose — it has to accept both an id and a
    # record, because it runs before the resolver does.
    it "reports a missing record as a :record_not_found decline" do
      result = described_class.call(vault: 999_999, direction: "debit", amount: 10)

      expect(result).to be_declined(:record_not_found)
    end
  end

  describe "nested result data" do
    subject(:result) { described_class.call(vault: vault, direction: "debit", amount: 25) }

    # DataObject re-wraps nested hashes as they are read, so depth costs the
    # caller nothing.
    it "reads nested values as methods" do
      expect(result.data.entry.amount).to eq(25)
      expect(result.data.entry.direction).to eq("debit")
    end

    it "reads the same values by key" do
      expect(result.data[:entry][:amount]).to eq(25)
    end

    it "wraps a nested object built from a shared fragment" do
      expect(result.data.vault.name).to eq(vault.house.name)
      expect(result.data.vault.standing).to eq("loyal")
    end
  end

  describe "a decline with data" do
    # The service catches RecordInvalid itself rather than letting
    # ApplicationService's rescue_from handle it, because it wants to attach
    # data — which a bare `use:` mapping cannot do.
    #
    # Note the input chosen here. A bad `direction` would NOT reach this code:
    # the argument schema's enum rejects it before the service is constructed.
    # `amount: 0` is the interesting case — the shared `gold_dragons` fragment
    # allows zero, so the schema passes it, and the model's
    # `numericality: { other_than: 0 }` is what refuses it.
    #
    # That is the layering working as intended: schemas describe shape, models
    # enforce domain rules, and the service translates the latter into a
    # decline with a code.
    subject(:result) { described_class.call(vault: vault, direction: "debit", amount: 0) }

    it "returns a decline rather than raising" do
      expect(result).to be_declined
    end

    # The service names ledger.invalid_entry in full. Its kind is the 422.
    it "declines with the full code of its catalog entry" do
      expect(result.reason.code).to eq(:"ledger.invalid_entry")
      expect(result.reason.kind).to eq(:unprocessable)
    end

    # Decline data lives on the reason. `result.data` is nil for a decline.
    it "carries its data on the reason" do
      expect(result.data).to be_nil
      expect(result.reason.data.detail).to be_present
    end

    # The catalog message is "Could not record the entry: %{detail}".
    it "interpolates the data into the catalog message" do
      expect(result.reason.message).to eq("Could not record the entry: #{result.reason.data.detail}")
    end

    # Proof the catalog entry's data schema is enforced: this decline omits
    # the required `detail`, so Servus raises rather than returning a
    # malformed decline.
    it "rejects decline data that does not match the catalog entry" do
      broken = stub_const("Ledger::BrokenDecline", Class.new(described_class) do
        def call = decline(:"ledger.invalid_entry", data: { unexpected: true })
      end)

      expect { broken.call(vault: vault, direction: "debit", amount: 1) }
        .to raise_error(Servus::InvalidResultError, /detail/)
    end

    # And the argument schema catching a bad direction first, which is what
    # made the example above need a different input.
    it "rejects a bad direction at the argument layer, before the service runs" do
      expect { described_class.call(vault: vault, direction: "sideways", amount: 10) }
        .to raise_error(Servus::ValidationError, /direction/)
    end
  end
end
