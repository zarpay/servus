# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Guard messages and codes — every form
# =============================================================================
#
# Features exercised:
#   - `failure(code, data:)` in a guard's `verify`: the full catalog code, and
#     the data
#   - The message, which comes from the catalog entry the code names, or from
#     its translation under servus.errors.<code>, interpolated with the data
#   - The data, checked against the catalog entry's data schema
#   - A code the catalog does not have
#   - A guard that forgets `verify`
#
# The guards here are the app's own. Forms the app has no guard for are shown
# with a guard defined in the example.
RSpec.describe "guard messages and codes" do
  let(:house) { create(:house, name: "Tully") }
  let(:vault) { create(:vault, house: house, gold_dragons: 100) }

  # Outside a service, enforce! raises the guard's failure, which carries
  # the error.
  def error_of(guard, **)
    guard.enforce!(**)
    nil
  rescue Servus::Failure => e
    e.error
  end

  def guard_failing_with(code, **options)
    Class.new(Servus::Guard) do
      define_method(:verify) { failure(code, **options) }
    end
  end

  # A guard has no message of its own. It names a code, and the message is
  # that code's, read the way any failure's is.
  describe "message" do
    it "is the catalog entry's, as written, when the guard has no data" do
      expect(error_of(Citadel::RecordedSigilGuard, house: create(:house, :unmarked)).message)
        .to eq("The Citadel has no sigil on record for this house")
    end

    it "is interpolated from the data when the catalog's has placeholders" do
      expect(error_of(SufficientGoldGuard, vault: vault, amount: 500).message)
        .to eq("Vault holds 100 dragons, needs 500")
    end

    # disloyal_house has no message in the catalog; config/locales/en.yml
    # holds it under servus.errors.disloyal_house.
    it "is read from servus.errors.<code> in I18n when the catalog has none" do
      house.update!(standing: "neutral")

      expect(error_of(LoyalHouseGuard, house: house).message)
        .to eq("House Tully is neutral; only loyal houses may move gold")
    end

    it "is filled from data the guard computes in verify" do
      expect(error_of(QuorumGuard, witnesses: [ house ], needed: 3).message)
        .to eq("Needs 3 witnesses, has 1")
    end

    # A catalog message is written in the default language. Its translations
    # live in locale files: config/locales/es.yml has this one.
    describe "in another locale" do
      subject(:message) do
        create(:vault, house: house, gold_dragons: 1)
        error_of(SponsorCanCoverGuard, sponsor: house, amount: 500).message
      end

      it "uses the catalog's in the default locale" do
        expect(message).to eq("House Tully cannot cover an opening balance of 500 dragons")
      end

      it "uses the locale file's translation when that locale is current" do
        expect(I18n.with_locale(:es) { message }).to start_with("La Casa Tully")
      end
    end

    # A placeholder the data does not fill is a bug in the guard, and reading
    # the message says so. Raising the failure reads it.
    it "raises when the data does not fill the message" do
      guard = stub_const("HalfFilledGuard", guard_failing_with(:quorum_not_met, data: { needed: 2 }))

      expect { guard.enforce! }.to raise_error(I18n::MissingInterpolationArgument)
    end

    it "is the catalog's when the guard gives no data" do
      vault.update!(sealed: true)

      expect(error_of(Ledger::UnsealedVaultGuard, vault: vault).message)
        .to eq("The ledger of a sealed vault cannot be read")
    end

    # iron_bank.frozen has no message in the catalog or a locale file, and no
    # guard in this app fails with it.
    it "is the kind in words for a code with no message anywhere" do
      guard = stub_const("FrozenGuard", guard_failing_with(:"iron_bank.frozen"))

      expect(error_of(guard).message).to eq("Locked")
    end

    # A guard can pass a message of its own to `failure`, as a service can;
    # none in this app does.
    it "is the one given to failure, when there is one" do
      guard = stub_const("OutspokenGuard", guard_failing_with(:"ledger.vault_sealed", message: "Sealed by the king"))

      expect(error_of(guard).message).to eq("Sealed by the king")
    end
  end

  describe "error" do
    it "is the full code the guard gave failure" do
      create(:vault, house: house, gold_dragons: 1)

      expect(error_of(SponsorCanCoverGuard, sponsor: house, amount: 500).code)
        .to eq(:"treasury.sponsor_cannot_cover")
    end

    # The code is written in full, even for a guard inside a namespace.
    it "takes its kind from the catalog entry" do
      vault.update!(sealed: true)
      error = error_of(Ledger::UnsealedVaultGuard, vault: vault)

      expect(error.code).to eq(:"ledger.vault_sealed")
      expect(error.kind).to eq(:conflict)
    end

    # A short code is not looked up: Ledger::ShortGuard's :vault_sealed is not
    # ledger.vault_sealed.
    it "raises for a code that is not in the catalog" do
      guard = stub_const("Ledger::ShortGuard", guard_failing_with(:vault_sealed))

      expect { guard.passes? }.to raise_error(Servus::Errors::UnknownCodeError, /vault_sealed/)
    end

    it "carries the data the guard gave failure" do
      expect(error_of(QuorumGuard, witnesses: [], needed: 2).data.to_h).to eq(needed: 2, present: 0)
    end

    # A guard's data has the contract of any failure's: the data schema of
    # its catalog entry, checked when the service's response is.
    it "has its data checked against the catalog entry's data schema" do
      guard = stub_const("HalfFilledGuard", guard_failing_with(:quorum_not_met, data: { needed: 2 }))
      service = stub_const("GuardSpec::Convene", Class.new(Servus::Base) do
        schema arguments: { type: "object" }

        define_method(:call) { guard.enforce! }
      end)

      expect { service.call }.to raise_error(Servus::InvalidResultError, /quorum_not_met/)
    end
  end

  describe "a guard with no verify" do
    it "raises NotImplementedError when it runs" do
      guard = stub_const("ForgetfulGuard", Class.new(Servus::Guard))

      expect { guard.passes? }.to raise_error(NotImplementedError, /ForgetfulGuard must implement #verify/)
    end
  end
end
