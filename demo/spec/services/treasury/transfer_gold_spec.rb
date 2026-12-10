# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Treasury::TransferGold::Service
# =============================================================================
#
# Features exercised:
#   - Argument and result schema validation, including $ref resolution
#   - Sibling-merge tightening a shared fragment at one call site
#   - SufficientGoldGuard.enforce! and `failure` in private methods, ending the
#     service with a failure that carries a code and a kind
#   - failure with checked data and a custom kind
#   - rescue_from converting an exception into a failure Response
#   - Lockdown: .new and #call are unavailable
#   - The Response object and DataObject access
#   - `transaction`, rolled back by a failure inside it
RSpec.describe Treasury::TransferGold::Service do
  let(:from_house) { create(:house) }
  let(:to_house) { create(:house) }
  let(:from_vault) { create(:vault, house: from_house, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault, house: to_house, gold_dragons: 0) }

  def transfer(amount, from: from_vault, to: to_vault)
    described_class.call(from_vault_id: from.id, to_vault_id: to.id, gold_dragons: amount)
  end

  describe "a successful transfer" do
    subject(:result) { transfer(250) }

    it "returns a successful Response" do
      expect(result).to be_service_success
    end

    it "moves the gold" do
      result
      expect(from_vault.reload.gold_dragons).to eq(750)
      expect(to_vault.reload.gold_dragons).to eq(250)
    end

    # Result data is wrapped in a DataObject, so it reads as methods rather
    # than hash lookups. Both work — the hash form is still there underneath.
    it "exposes result data by method and by key" do
      expect(result.data.transferred).to eq(250)
      expect(result.data[:transferred]).to eq(250)
    end
  end

  describe "argument validation" do
    # The schema runs before the service is even constructed, which is what
    # lets `call` assume its inputs. A ValidationError is a caller bug, not a
    # business outcome — hence a raise rather than a failure Response.
    it "raises rather than failing when a required argument is missing" do
      expect { described_class.call(from_vault_id: from_vault.id, gold_dragons: 5) }
        .to raise_error(Servus::ValidationError, /to_vault_id/)
    end

    it "raises when an argument is the wrong type" do
      expect { transfer("many") }
        .to raise_error(Servus::ValidationError, /gold_dragons/)
    end

    # The shared `core` fragment allows zero. This service's schema overrides
    # `minimum` to 1 with a sibling key, because a transfer of nothing is
    # meaningless — without touching the shared definition.
    it "rejects zero, which the shared fragment would have allowed" do
      expect { transfer(0) }
        .to raise_error(Servus::ValidationError, /gold_dragons/)
    end

    it "still allows zero for the shared fragment itself" do
      expect(Servus::Schema.resolve("core", "$defs", "gold_dragons")["minimum"]).to eq(0)
    end
  end

  describe "preconditions" do
    # Not a guard: a `failure` in the private refuse_rebellious_house!. It
    # ends the service all the same.
    it "refuses to move gold for a rebellious house" do
      from_house.update!(standing: "rebellious")

      expect(transfer(10)).to be_service_failure(:"treasury.house_rebellious", kind: :forbidden)
        .with_data(name: from_house.name)
    end

    # A neutral house may move gold; only a rebellious one may not.
    it "moves gold for a neutral house" do
      from_house.update!(standing: "neutral")

      expect(transfer(10)).to be_service_success
    end

    it "refuses to move gold out of a sealed vault" do
      from_vault.update!(sealed: true)

      expect(transfer(10)).to be_service_failure(:"treasury.vault_sealed", kind: :conflict)
        .with_message("A sealed vault moves no gold")
    end

    # The failure comes inside `transaction`, after the withdrawal was
    # written. It rolls the withdrawal back.
    it "rolls back the withdrawal when the receiving vault is sealed" do
      to_vault.update!(sealed: true)

      expect(transfer(10)).to be_service_failure(:"treasury.vault_sealed")
      expect(from_vault.reload.gold_dragons).to eq(1_000)
      expect(to_vault.reload.gold_dragons).to eq(0)
    end

    # SufficientGoldGuard.enforce!, a guard other services share.
    it "refuses to move more gold than the vault holds" do
      expect(transfer(99_999)).to be_service_failure(:"treasury.insufficient_gold")
    end

    # The matcher takes what `error.matches?` takes: the full code, the
    # group, or the kind as a keyword.
    it "matches the failure by full code, group or kind" do
      result = transfer(99_999)

      expect(result).to be_service_failure(:"treasury.insufficient_gold")
      expect(result).to be_service_failure(:treasury)
      expect(result).to be_service_failure(kind: :unprocessable)
    end

    # A guard's message comes from its catalog entry, filled with the data
    # the guard gives `failure`.
    it "carries the catalog message, filled with the guard's data" do
      expect(transfer(99_999)).to be_service_failure(:"treasury.insufficient_gold")
        .with_message("Vault holds 1000 dragons, needs 99999")
    end

    it "leaves both balances untouched when a guard halts it" do
      expect { transfer(99_999) }.not_to change { from_vault.reload.gold_dragons }
    end
  end

  describe "failure" do
    # Not a guard: the service ends itself from a private method, which
    # `failure` can do because it ends the service wherever it is called. The
    # code is written in full.
    subject(:result) { transfer(10) }

    before { from_house.update!(attainted: true) }

    it "fails with the catalog code" do
      expect(result).to be_service_failure(:"treasury.house_attainted")
    end

    # The entry's data schema requires `name`, and its message interpolates it.
    it "carries the data its catalog entry declares" do
      expect(result).to be_service_failure(:"treasury.house_attainted").with_data(name: from_house.name)
      expect(result.error.message).to eq("House #{from_house.name} is attainted and may not move gold")
    end

    # `attainted` is a kind this app adds in config/servus/errors/shared.yml.
    it "has the custom kind, which the catalog answers with a 451" do
      expect(result.error.kind).to eq(:attainted)
      expect(Servus::Errors.catalog.kinds.status(:attainted)).to eq(451)
    end

    it "leaves the gold where it was" do
      expect { result }.not_to change { from_vault.reload.gold_dragons }
    end
  end

  describe "rescue_from" do
    subject(:result) { described_class.call(from_vault_id: 999_999, to_vault_id: to_vault.id, gold_dragons: 1) }

    # Inherited from ApplicationService. Without it, the RecordNotFound raised
    # by `Vault.find` would escape and 500 the request.
    it "turns a missing record into a :record_not_found failure" do
      expect(result).to be_service_failure(:record_not_found)
    end

    # The kind is what a controller turns into a status.
    it "carries the not_found kind through to the caller" do
      expect(result.error.kind).to eq(:not_found)
    end

    # The message comes from the catalog, so the exception's text does not
    # leak to a client. The exception itself is kept for logging.
    it "keeps the exception as the error's cause" do
      expect(result.error.message).to eq("No such record")
      expect(result.error.cause).to be_a(ActiveRecord::RecordNotFound)
    end
  end

  describe "lockdown" do
    # Both are private, so a caller cannot skip the lifecycle that runs
    # validation, guards, logging, and event emission. The gem makes bypassing
    # it impossible rather than merely discouraged.
    it "does not allow direct instantiation" do
      expect { described_class.new(from_vault_id: 1, to_vault_id: 2, gold_dragons: 3) }
        .to raise_error(NoMethodError)
    end
  end

  describe "its schemas" do
    it "declares arguments and a result" do
      expect(described_class).to have_schema(:arguments)
      expect(described_class).to have_schema(:result)
    end

    # The shape of a failure's data is declared per code, in the error
    # catalog, so this service needs no failure schema of its own.
    it "leaves failure data to the catalog" do
      expect(described_class).not_to have_schema(:failure)
      expect(Servus::Errors.catalog[:"treasury.house_attainted"].data).to include("required" => ["name"])
    end

    # Refs are resolved when the schema is read, so what validation sees is a
    # self-contained document with no $ref left in it.
    it "resolves its refs" do
      expect(described_class.schema_for(:arguments).to_s).not_to include("$ref")
      expect(described_class.schema_for(:arguments).dig("properties", "from_vault_id", "type"))
        .to eq("integer")
    end
  end
end
