# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Guard messages and codes — every form
# =============================================================================
#
# Features exercised:
#   - `message` as a String, a String with data, a Symbol, a Hash of locales
#     and a Proc
#   - `error` with a full code, a short code, and not at all
#   - The class readers: error_code, message_template, message_block
#   - `kwargs`, and reading a kwarg as a method
#   - Guards under a namespace, and the method names they get
#   - A guard that forgets `test?`
#
# The guards here are the app's own. Two Symbol forms have no guard in the app
# because they need locale keys this demo does not have; they are shown with a
# guard defined in the example.
RSpec.describe "guard messages and codes" do
  let(:house) { create(:house, name: "Tully") }
  let(:vault) { create(:vault, house: house, gold_dragons: 100) }

  def error_of(guard, **)
    guard.new(**).error
  end

  describe "message" do
    it "is used as written when it is a plain String" do
      expect(error_of(Citadel::RecordedSigilGuard, house: house).message)
        .to eq("The Citadel has no sigil on record for this house")
    end

    it "is interpolated from the data block when it is a String with placeholders" do
      expect(error_of(SufficientGoldGuard, vault: vault, amount: 500).message)
        .to eq("Vault holds 100 dragons, needs 500")
    end

    it "is looked up under guards. in I18n when it is a Symbol" do
      expect(error_of(LoyalHouseGuard, house: house).message)
        .to eq("House Tully is loyal; only loyal houses may move gold")
    end

    it "is evaluated inside the guard when it is a Proc" do
      expect(error_of(QuorumGuard, witnesses: [ house ], needed: 3).message)
        .to eq("Needs 3 witnesses, has 1")
    end

    describe "as a Hash of locales" do
      subject(:message) { error_of(SponsorCanCoverGuard, sponsor: house, amount: 500).message }

      it "uses the current locale" do
        expect(message).to eq("House Tully cannot cover an opening balance of 500 dragons")
      end

      it "uses another locale when that is current" do
        expect(I18n.with_locale(:es) { message }).to start_with("La Casa Tully")
      end
    end

    # A locale the Hash does not list falls back to :en.
    it "falls back to :en for a locale the Hash does not have" do
      resolver = Servus::Support::MessageResolver.new(template: SponsorCanCoverGuard.message_template,
                                                      data: { sponsor: "Tully", amount: 5 })

      allow(I18n).to receive(:locale).and_return(:fr)

      expect(resolver.resolve).to eq("House Tully cannot cover an opening balance of 5 dragons")
    end

    # With neither the current locale nor :en, the first one listed is used.
    it "falls back to the first locale when the Hash has no :en" do
      resolver = Servus::Support::MessageResolver.new(template: { es: "El invierno se acerca" })

      expect(resolver.resolve).to eq("El invierno se acerca")
    end

    # A placeholder the data block does not fill is a bug in the guard. The
    # template is returned as written, with a warning, so the failure is
    # still reported.
    it "returns the template as written when the data does not fill it" do
      resolver = Servus::Support::MessageResolver.new(template: "Needs %<needed>s", data: { wanted: 2 })

      expect { expect(resolver.resolve).to eq("Needs %<needed>s") }
        .to output(/interpolation failed/).to_stderr
    end

    it "is the catalog's when the guard declares none" do
      expect(error_of(Ledger::UnsealedVaultGuard, vault: vault).message)
        .to eq("The ledger of a sealed vault cannot be read")
    end

    describe "Symbols this app has no guard for" do
      def guard_saying(template)
        Class.new(Servus::Guard) do
          message template

          def test? = false
        end
      end

      # A Symbol with a dot in it is a full I18n key, not one under guards.
      it "reads a dotted Symbol as a full I18n key" do
        guard = stub_const("FullKeyGuard", guard_saying(:"servus.errors.disloyal_house"))

        expect(error_of(guard).message).to eq("Only loyal houses may move gold")
      end

      it "humanizes a Symbol with no translation" do
        guard = stub_const("UntranslatedGuard", guard_saying(:winter_is_coming))

        expect(error_of(guard).message).to eq("Winter is coming")
      end
    end
  end

  describe "error" do
    it "is the full code the guard declared" do
      expect(error_of(SponsorCanCoverGuard, sponsor: house, amount: 1).code)
        .to eq(:"treasury.insufficient_gold")
    end

    # A short code is looked up in the guard's own namespace.
    it "finds a short code in the guard's namespace" do
      error = error_of(Ledger::UnsealedVaultGuard, vault: vault)

      expect(error.code).to eq(:"ledger.vault_sealed")
      expect(error.kind).to eq(:conflict)
    end

    it "is the kind :unprocessable when the guard declares none" do
      error = error_of(QuorumGuard, witnesses: [], needed: 2)

      expect(error.kind).to eq(:unprocessable)
      expect(error.code).to eq(:unprocessable)
    end

    it "is always marked as a guard's" do
      expect(error_of(QuorumGuard, witnesses: [], needed: 2)).to be_guard
    end
  end

  describe "the class readers" do
    it "reads back the code" do
      expect(Ledger::UnsealedVaultGuard.error_code).to eq(:vault_sealed)
      expect(QuorumGuard.error_code).to be_nil
    end

    it "reads back the message template in the form it was given" do
      expect(Citadel::RecordedSigilGuard.message_template).to be_a(String)
      expect(LoyalHouseGuard.message_template).to eq(:disloyal_house)
      expect(SponsorCanCoverGuard.message_template.keys).to eq(%i[en es])
      expect(QuorumGuard.message_template).to be_a(Proc)
      expect(Ledger::UnsealedVaultGuard.message_template).to be_nil
    end

    it "reads back the data block, when there is one" do
      expect(SponsorCanCoverGuard.message_block).to be_a(Proc)
      expect(Citadel::RecordedSigilGuard.message_block).to be_nil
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
