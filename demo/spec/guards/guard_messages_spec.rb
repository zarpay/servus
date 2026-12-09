# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Guard messages and codes — every form
# =============================================================================
#
# Features exercised:
#   - `error :code do ... end`: the code, and a block returning the data
#   - The message, which comes from the catalog entry the code names, or from
#     its translation under servus.errors.<code>, interpolated with the data
#   - A guard that declares no code, failing with servus.guards.failed
#   - The class readers: error_code, error_data
#   - `kwargs`, and reading a kwarg as a method
#   - Guards under a namespace, and the method names they get
#   - A guard that forgets `test?`
#
# The guards here are the app's own. Forms the app has no guard for are shown
# with a guard defined in the example.
RSpec.describe "guard messages and codes" do
  let(:house) { create(:house, name: "Tully") }
  let(:vault) { create(:vault, house: house, gold_dragons: 100) }

  def error_of(guard, **)
    guard.new(**).error
  end

  # A guard has no message of its own. It names a code, and the message is
  # that code's, read the way any failure's is.
  describe "message" do
    it "is the catalog entry's, as written, when the guard has no data" do
      expect(error_of(Citadel::RecordedSigilGuard, house: house).message)
        .to eq("The Citadel has no sigil on record for this house")
    end

    it "is interpolated from the data block when the catalog's has placeholders" do
      expect(error_of(SufficientGoldGuard, vault: vault, amount: 500).message)
        .to eq("Vault holds 100 dragons, needs 500")
    end

    # disloyal_house has no message in the catalog; config/locales/en.yml
    # holds it under servus.errors.disloyal_house.
    it "is read from servus.errors.<code> in I18n when the catalog has none" do
      expect(error_of(LoyalHouseGuard, house: house).message)
        .to eq("House Tully is loyal; only loyal houses may move gold")
    end

    it "is filled from data the block computes inside the guard" do
      expect(error_of(QuorumGuard, witnesses: [ house ], needed: 3).message)
        .to eq("Needs 3 witnesses, has 1")
    end

    # A catalog message is written in the default language. Its translations
    # live in locale files: config/locales/es.yml has this one.
    describe "in another locale" do
      subject(:message) { error_of(SponsorCanCoverGuard, sponsor: house, amount: 500).message }

      it "uses the catalog's in the default locale" do
        expect(message).to eq("House Tully cannot cover an opening balance of 500 dragons")
      end

      it "uses the locale file's translation when that locale is current" do
        expect(I18n.with_locale(:es) { message }).to start_with("La Casa Tully")
      end
    end

    # A placeholder the data block does not fill is a bug in the guard, and
    # reading the message says so.
    it "raises when the data does not fill the message" do
      guard = stub_const("HalfFilledGuard", Class.new(Servus::Guard) do
        error(:quorum_not_met) { { needed: 2 } }

        def test? = false
      end)

      expect { error_of(guard).message }.to raise_error(I18n::MissingInterpolationArgument)
    end

    it "is the catalog's when the guard gives no data" do
      expect(error_of(Ledger::UnsealedVaultGuard, vault: vault).message)
        .to eq("The ledger of a sealed vault cannot be read")
    end

    describe "codes this app has no guard for" do
      def guard_failing_with(code)
        Class.new(Servus::Guard) do
          error code

          def test? = false
        end
      end

      # iron_bank.frozen has no message in the catalog or a locale file.
      it "is the kind in words for a code with no message anywhere" do
        guard = stub_const("FrozenGuard", guard_failing_with(:"iron_bank.frozen"))

        expect(error_of(guard).message).to eq("Locked")
      end

      it "is servus.guards.failed's for a guard that declares no code" do
        guard = stub_const("SilentGuard", Class.new(Servus::Guard) { def test? = false })

        expect(error_of(guard).message).to eq("A precondition was not met")
      end
    end

    # The `message` DSL is gone: a message lives in the catalog.
    it "cannot be declared on the guard" do
      expect(Servus::Guard).not_to respond_to(:message)
    end
  end

  describe "error" do
    it "is the full code the guard declared" do
      expect(error_of(SponsorCanCoverGuard, sponsor: house, amount: 1).code)
        .to eq(:"treasury.sponsor_cannot_cover")
    end

    # The code is written in full, even for a guard inside a namespace.
    it "takes its kind from the catalog entry" do
      error = error_of(Ledger::UnsealedVaultGuard, vault: vault)

      expect(error.code).to eq(:"ledger.vault_sealed")
      expect(error.kind).to eq(:conflict)
    end

    it "is servus.guards.failed, of kind :unprocessable, when the guard declares none" do
      guard = stub_const("SilentGuard", Class.new(Servus::Guard) { def test? = false })
      error = error_of(guard)

      expect(error.kind).to eq(:unprocessable)
      expect(error.code).to eq(:"servus.guards.failed")
    end

    # A short code is not looked up; the error is built when the guard fails.
    it "raises for a code that is not in the catalog" do
      guard = stub_const("Ledger::ShortGuard", Class.new(Servus::Guard) do
        error :vault_sealed

        def test? = false
      end)

      expect { error_of(guard) }
        .to raise_error(Servus::Errors::UnknownCodeError, /"citadel.vault_sealed", :"ledger.vault_sealed"/)
    end

    it "is always marked as a guard's" do
      expect(error_of(QuorumGuard, witnesses: [], needed: 2)).to be_guard
    end

    it "carries the data the block returned" do
      expect(error_of(QuorumGuard, witnesses: [], needed: 2).data.to_h).to eq(needed: 2, present: 0)
    end
  end

  describe "the class readers" do
    it "reads back the code" do
      expect(Ledger::UnsealedVaultGuard.error_code).to eq(:"ledger.vault_sealed")
      expect(QuorumGuard.error_code).to eq(:quorum_not_met)
      expect(Class.new(Servus::Guard).error_code).to eq(:"servus.guards.failed")
    end

    it "reads back the data block, when there is one" do
      expect(SponsorCanCoverGuard.error_data).to be_a(Proc)
      expect(Citadel::RecordedSigilGuard.error_data).to be_nil
    end
  end

  describe "kwargs" do
    subject(:guard) { SponsorCanCoverGuard.new(sponsor: house, amount: 500) }

    it "holds what the guard was called with" do
      expect(guard.kwargs).to eq(sponsor: house, amount: 500)
    end

    it "reads each as a method" do
      expect(guard.sponsor).to eq(house)
      expect(guard).to respond_to(:amount)
      expect(guard).not_to respond_to(:vault)
    end
  end

  describe "method names" do
    # The name comes from the class's last segment, less "Guard". The
    # namespace is not part of it.
    it "drops the namespace" do
      expect(Servus::Base.instance_methods)
        .to include(:enforce_unsealed_vault!, :check_unsealed_vault?, :enforce_recorded_sigil!, :check_recorded_sigil?)
    end

    it "gives every guard both forms" do
      expect(Servus::Base.instance_methods)
        .to include(:enforce_quorum!, :check_quorum?, :enforce_sponsor_can_cover!, :check_sponsor_can_cover?)
    end
  end

  describe "a guard with no test?" do
    it "raises NotImplementedError when it runs" do
      guard = stub_const("ForgetfulGuard", Class.new(Servus::Guard))

      expect { guard.new.test? }.to raise_error(NotImplementedError)
    end
  end
end
