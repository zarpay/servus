# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Services in ActiveRecord transactions, and services calling services
# =============================================================================
#
# Features exercised:
#   - `failure` inside a transaction commits it (as documented): it is a
#     `throw`, which ActiveRecord treats as a normal exit
#   - `error!`, and any exception, roll it back
#   - An exception rolled back and then turned into a failure by rescue_from
#   - A service that calls another service, and passes its failed response
#     through unchanged
#   - The calls of a composed service in one transaction, all or nothing,
#     with ActiveRecord::Rollback
#   - `error!` in a called service passing out through the caller
#   - `requires_new: true`, so a called service's rollback holds inside its
#     caller's transaction
#
# Subjects: Proving::Services::PayTithe::Service and
# Proving::Services::CollectTithes::Service.
#
# The examples run inside the transaction rspec-rails opens for each one.
# That transaction is not joinable, so each `transaction` a service opens is a
# savepoint of its own, which commits or rolls back as it would in production.
RSpec.describe "Proving::Services: transactions and composition" do
  let(:stark)  { create(:house, name: "Stark") }
  let(:tully)  { create(:house, name: "Tully") }
  let(:vault)  { create(:vault, house: stark, gold_dragons: 100) }
  let(:crown)  { create(:vault, gold_dragons: 1_000) }
  let(:pay)    { Proving::Services::PayTithe::Service }

  def service(&body)
    stub_const("ProvingSpec::Transaction#{SecureRandom.hex(4).upcase}", Class.new(ApplicationService, &body))
  end

  describe "failure inside a transaction" do
    # The pitfall the docs warn about, shown with a service written to fall
    # into it. PayTithe checks before it writes for this reason.
    let(:careless) do
      service do
        def call
          ActiveRecord::Base.transaction do
            Raven.create!(house: House.find_by!(name: "Stark"), message: "Sent before the check")
            failure(:"proving_services.host.winter_march")
          end
        end
      end
    end

    before { stark }

    it "ends the service with the failure" do
      expect(careless.call).to be_service_failure(:"proving_services.host.winter_march")
    end

    it "commits what was written before it" do
      expect { careless.call }.to change(Raven, :count).by(1)
    end

    it "commits inside with_lock as well" do
      klass = service do
        def call
          house = House.find_by!(name: "Stark")
          house.with_lock do
            house.update!(sigil: "grey wolf")
            failure(:"proving_services.host.winter_march")
          end
        end
      end

      klass.call

      expect(stark.reload.sigil).to eq("grey wolf")
    end

    it "is rolled back with ActiveRecord::Rollback raised before it" do
      klass = service do
        def call
          ActiveRecord::Base.transaction do
            Raven.create!(house: House.find_by!(name: "Stark"), message: "Undone")
            raise ActiveRecord::Rollback
          end
          failure(:"proving_services.host.winter_march")
        end
      end

      expect { klass.call }.not_to change(Raven, :count)
    end
  end

  describe "PayTithe" do
    subject(:paid) { pay.call(vault: vault, crown_vault: crown, tithe: 40) }

    it "moves the tithe and writes both sides to the ledger" do
      expect(paid.data.to_h).to eq(vault_id: vault.id, paid: 40, balance: 60)
      expect(crown.reload.gold_dragons).to eq(1_040)
      expect(LedgerEntry.order(:id).pluck(:vault_id, :direction, :amount)).to eq([[vault.id, "debit", 40], [crown.id, "credit", 40]])
    end

    it "uses the memo's default" do
      paid

      expect(LedgerEntry.distinct.pluck(:memo)).to eq(["Tithe to the crown"])
    end

    it "refuses a tithe of nothing, through the $ref and the minimum beside it" do
      expect { pay.call(vault: vault, crown_vault: crown, tithe: 0) }.to raise_error(Servus::InvalidArgumentsError, %r{/tithe})
    end

    describe "a sealed vault, checked before the first write" do
      let(:vault) { create(:vault, :sealed, house: stark, gold_dragons: 100) }

      it "fails, writing nothing" do
        expect(paid).to be_service_failure(:"proving_services.tithe.vault_sealed")
        expect(paid.error.message).to eq("The vault of House Stark is sealed; no tithe can leave it")
        expect(crown.reload.gold_dragons).to eq(1_000)
        expect(LedgerEntry.count).to eq(0)
      end
    end

    describe "a vault that cannot pay" do
      subject(:paid) { pay.call(vault: vault, crown_vault: crown, tithe: 150) }

      it "fails with record_invalid, through ApplicationService's rescue_from block" do
        expect(paid).to be_service_failure(:record_invalid)
        expect(paid.error.message).to eq("Gold dragons must be greater than or equal to 0")
        expect(paid.error.data.errors).to eq(["Gold dragons must be greater than or equal to 0"])
      end

      it "keeps the exception as the cause" do
        expect(paid.error.cause).to be_a(ActiveRecord::RecordInvalid)
      end

      # The exception left the transaction before rescue_from saw it, so
      # the crown's credit, written first, is gone.
      it "rolls back the credit already written" do
        paid

        expect(crown.reload.gold_dragons).to eq(1_000)
        expect(vault.reload.gold_dragons).to eq(100)
      end
    end

    describe "error!: a crown vault found sealed mid-payment" do
      let(:crown) { create(:vault, :sealed, gold_dragons: 1_000) }

      it "raises Servus::Failure" do
        expect { paid }.to raise_error(Servus::Failure::Internal, /crown's vault is sealed/)
      end

      it "rolls back both writes" do
        expect { paid }.to raise_error(Servus::Failure)

        expect(crown.reload.gold_dragons).to eq(1_000)
        expect(vault.reload.gold_dragons).to eq(100)
        expect(LedgerEntry.count).to eq(0)
      end
    end

    # A caller's own transaction does not swallow PayTithe's rollback: the
    # service opens a savepoint of its own with requires_new: true.
    it "rolls back its own writes inside a caller's transaction, which carries on" do
      ActiveRecord::Base.transaction do
        expect(pay.call(vault: vault, crown_vault: crown, tithe: 150)).to be_service_failure(:record_invalid)
        Raven.create!(house: stark, message: "The caller carried on")
      end

      expect(crown.reload.gold_dragons).to eq(1_000)
      expect(Raven.count).to eq(1)
    end

    # Without requires_new, the inner `transaction` joins the caller's, and
    # an exception the service rescues undoes nothing until the caller does.
    it "would leak the credit into a caller's transaction without requires_new" do
      joined = service do
        schema arguments: { type: "object", properties: { vault: {}, crown: {} } }
        def call
          Vault.transaction do
            @crown.deposit!(150)
            @vault.withdraw!(150)
          end
          success
        end
      end

      ActiveRecord::Base.transaction { joined.call(vault: vault, crown: crown) }

      expect(crown.reload.gold_dragons).to eq(1_150)
    end
  end

  describe "CollectTithes, which calls PayTithe for each vault" do
    let(:collect) { Proving::Services::CollectTithes::Service }
    let(:other)   { create(:vault, house: tully, gold_dragons: 300) }

    it "pays every tithe and reports the total" do
      result = collect.call(vaults: [vault.id, other.id], crown_vault: crown.id, tithe: 50)

      expect(result.data.to_h).to eq(paid: 2, total: 100, crown_balance: 1_100)
      expect([vault.reload.gold_dragons, other.reload.gold_dragons]).to eq([50, 250])
    end

    describe "when one tithe fails" do
      # The second vault (by id) holds 300; the first only 100.
      subject(:result) { collect.call(vaults: [vault.id, other.id], crown_vault: crown.id, tithe: 200) }

      it "returns PayTithe's failure unchanged" do
        expect(result).to be_service_failure(:record_invalid)
        expect(result.error.cause).to be_a(ActiveRecord::RecordInvalid)
        expect(result.error.data.errors).to eq(["Gold dragons must be greater than or equal to 0"])
      end

      it "returns the very response PayTithe returned" do
        returned = nil
        allow(pay).to receive(:call).and_wrap_original { |original, **args| returned = original.call(**args) }

        expect(result).to equal(returned)
      end

      it "rolls back the tithes already paid" do
        other.update!(gold_dragons: 300)
        later = create(:vault, house: create(:house, name: "Arryn"), gold_dragons: 50)

        result = collect.call(vaults: [other.id, later.id], crown_vault: crown.id, tithe: 200)

        expect(result).to be_service_failure(:record_invalid)
        expect(other.reload.gold_dragons).to eq(300)
        expect(crown.reload.gold_dragons).to eq(1_000)
        expect(LedgerEntry.count).to eq(0)
      end

      it "passes a sealed vault's failure through, with its data" do
        sealed = create(:vault, :sealed, house: create(:house, name: "Frey"))

        result = collect.call(vaults: [sealed.id], crown_vault: crown.id, tithe: 10)

        expect(result).to be_service_failure(:"proving_services.tithe.vault_sealed")
        expect(result.error.data.house).to eq("Frey")
        expect(result.error.matches?(:"proving_services.tithe")).to be(true)
      end
    end

    describe "when PayTithe raises with error!" do
      let(:crown) { create(:vault, :sealed, gold_dragons: 1_000) }

      it "raises the same Servus::Failure to the caller" do
        expect { collect.call(vaults: [vault.id, other.id], crown_vault: crown.id, tithe: 10) }
          .to raise_error(Servus::Failure::Internal) { |failure| expect(failure.error.code).to eq(:"proving_services.tithe.crown_vault_sealed") }
      end

      it "rolls everything back" do
        expect { collect.call(vaults: [vault.id, other.id], crown_vault: crown.id, tithe: 10) }.to raise_error(Servus::Failure)

        expect([vault.reload.gold_dragons, other.reload.gold_dragons, crown.reload.gold_dragons]).to eq([100, 300, 1_000])
      end
    end

    # A failure passed through is checked against the passing service's own
    # failure schema, as one it made itself would be.
    it "is checked against the composing service's failure schema" do
      strict = stub_const("ProvingSpec::StrictCollector", Class.new(collect) do
        schema failure: { type: "object", properties: { code: { "enum" => %w[record_not_found] } } }
      end)
      sealed = create(:vault, :sealed, house: create(:house, name: "Frey"))

      expect { strict.call(vaults: [sealed.id], crown_vault: crown.id, tithe: 10) }
        .to raise_error(Servus::InvalidResultError, /Invalid failure proving_services.tithe.vault_sealed from ProvingSpec::StrictCollector/)
    end

    it "is refused an empty list by its schema" do
      expect { collect.call(vaults: [], crown_vault: crown.id, tithe: 10) }.to raise_error(Servus::InvalidArgumentsError)
    end

    it "logs each call, the called services' included" do
      lines = []
      subscriber = ->(*, payload) { lines << payload[:service].name if payload[:service] }

      ActiveSupport::Notifications.subscribed(subscriber, "call.servus") do
        collect.call(vaults: [vault.id, other.id], crown_vault: crown.id, tithe: 10)
      end

      expect(lines.tally).to eq("Proving::Services::PayTithe::Service" => 2, "Proving::Services::CollectTithes::Service" => 1)
    end
  end
end
