# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Guards — enforce! and passes?
# =============================================================================
#
# Features exercised:
#   - Guard.enforce!, ending the running service from `call` and from a
#     private method the service calls
#   - Guard.passes?, answering true or false and ending nothing
#   - Guard.enforce! outside a service, raising Servus::Error
#   - The catalog code and kind a declined guard carries out to the caller
#   - A guard decline being an ordinary decline
#   - `schema arguments:` on a guard: arguments checked before it is built,
#     and `decline` being private
#
# Guards are mostly tested through a service, because that is where they run:
# `enforce!` ends the running service with the guard's decline, exactly as
# `decline` does, and `Servus::Base.call` returns it.
RSpec.describe "guards" do
  # A minimal service whose only job is to run one guard. Real services do more,
  # but a focused fixture keeps the assertions about the guard.
  let(:gold_service) do
    stub_const("GuardSpec::MoveGold", Class.new(Servus::Base) do
      schema arguments: {
        type: "object",
        required: %w[vault amount],
        properties: {
          vault: { "type" => "object" },
          amount: { "type" => "integer" }
        }
      }

      def call
        SufficientGoldGuard.enforce!(vault: vault, amount: amount)
        vault.update!(gold_dragons: vault.gold_dragons - amount)
        complete(moved: amount)
      end
    end)
  end

  let(:house_service) do
    stub_const("GuardSpec::ActOnBehalf", Class.new(Servus::Base) do
      schema arguments: {
        type: "object",
        required: %w[house],
        properties: {
          house: { "type" => "object" }
        }
      }

      def call
        LoyalHouseGuard.enforce!(house: house)
        complete(acted: true)
      end
    end)
  end

  describe "SufficientGoldGuard.enforce! from call" do
    let(:vault) { create(:vault, gold_dragons: 100) }

    it "lets the service proceed when the vault holds enough" do
      expect(gold_service.call(vault: vault, amount: 50)).to be_completed
      expect(vault.reload.gold_dragons).to eq(50)
    end

    it "ends the service when it does not" do
      result = gold_service.call(vault: vault, amount: 500)

      expect(result).to be_declined(:"treasury.insufficient_gold")
      expect(vault.reload.gold_dragons).to eq(100)
    end

    # The whole reason this is a guard: the decline carries the code the guard
    # gave `decline`, and the kind the catalog gives that code. A controller
    # answers from those without knowing anything about vaults.
    it "carries its catalog code and kind on the reason" do
      reason = gold_service.call(vault: vault, amount: 500).reason

      expect(reason.code).to eq(:"treasury.insufficient_gold")
      expect(reason.kind).to eq(:unprocessable)
    end

    # A guard has no message of its own. The catalog entry's message,
    # "Vault holds %{balance} dragons, needs %{needed}", is filled from the
    # data the guard gives `decline`.
    it "fills the catalog message with the guard's data" do
      result = gold_service.call(vault: vault, amount: 500)

      expect(result).to be_declined(:"treasury.insufficient_gold")
        .with_message("Vault holds 100 dragons, needs 500")
        .with_data(balance: 100, needed: 500)
    end

    # Nothing marks a guard's decline: it is the decline the service would
    # have returned had it called `decline` with the same code and data.
    it "is an ordinary decline, the same as one the service returns itself" do
      plain = stub_const("GuardSpec::PlainDecline", Class.new(Servus::Base) do
        schema arguments: { type: "object" }

        def call = decline(:"treasury.insufficient_gold", data: { balance: 100, needed: 500 })
      end)

      expect(gold_service.call(vault: vault, amount: 500).reason.to_h).to eq(plain.call.reason.to_h)
    end
  end

  # `enforce!` does not return a value for `call` to check: it ends the
  # service itself, from however deep in the service it is called.
  describe "enforce! from a private method" do
    let(:service) do
      stub_const("GuardSpec::Vouch", Class.new(Servus::Base) do
        schema arguments: {
          type: "object",
          required: %w[house],
          properties: {
            house: { "type" => "object" }
          }
        }

        def call
          vouch!
          complete(vouched: true)
        end

        private

        def vouch!
          LoyalHouseGuard.enforce!(house: house)
        end
      end)
    end

    it "ends the service, which goes no further" do
      expect(service.call(house: create(:house, :rebellious))).to be_declined(:disloyal_house)
    end

    it "lets the service carry on when the guard passes" do
      expect(service.call(house: create(:house))).to be_completed
    end
  end

  # `passes?` asks the same question without ending anything.
  describe "passes?" do
    let(:vault) { create(:vault, gold_dragons: 100) }

    it "is true when the guard passes, and false when it does not" do
      expect(SufficientGoldGuard.passes?(vault: vault, amount: 1)).to be(true)
      expect(SufficientGoldGuard.passes?(vault: vault, amount: 10_000)).to be(false)
    end

    it "lets the service carry on either way" do
      checker = stub_const("GuardSpec::Checker", Class.new(Servus::Base) do
        schema arguments: {
          type: "object",
          required: %w[vault],
          properties: {
            vault: { "type" => "object" }
          }
        }

        def call
          complete(enough: SufficientGoldGuard.passes?(vault: vault, amount: 1),
                  plenty: SufficientGoldGuard.passes?(vault: vault, amount: 10_000))
        end
      end)

      result = checker.call(vault: vault)

      expect(result).to be_completed
      expect(result.data.to_h).to eq(enough: true, plenty: false)
    end
  end

  # Outside a service there is nothing to end, so enforce! raises the decline,
  # as `error!` does. Useful in a policy object, a job or a console.
  describe "enforce! outside a service" do
    let(:vault) { create(:vault, gold_dragons: 1) }

    it "raises Servus::Error with the guard's reason" do
      expect { SufficientGoldGuard.enforce!(vault: vault, amount: 999) }
        .to raise_service_error(:"treasury.insufficient_gold", kind: :unprocessable)
    end

    it "raises the Servus::Error subclass of the reason's kind, with its status" do
      expect { SufficientGoldGuard.enforce!(vault: vault, amount: 999) }
        .to raise_error(Servus::Error::Unprocessable) { |error| expect(error.status).to eq(422) }
    end

    it "returns nil when the guard passes" do
      expect(SufficientGoldGuard.enforce!(vault: vault, amount: 1)).to be_nil
    end
  end

  describe "LoyalHouseGuard" do
    it "passes for a loyal house" do
      expect(house_service.call(house: create(:house))).to be_completed
    end

    it "declines for a rebellious one" do
      result = house_service.call(house: create(:house, :rebellious))

      expect(result).to be_declined(:disloyal_house)
    end

    # disloyal_house has no message in the catalog. The text below lives in
    # config/locales/en.yml under servus.codes.disloyal_house, not in the
    # guard or the catalog.
    it "resolves its message through I18n with interpolation" do
      house = create(:house, :rebellious, name: "Greyjoy")
      result = house_service.call(house: house)

      expect(result.reason.message)
        .to eq("House Greyjoy is rebellious; only loyal houses may move gold")
    end

    # The guard says which code; the catalog says that code is `forbidden`.
    # Nothing in the guard mentions a status.
    it "is forbidden, a kind the catalog gives its code" do
      reason = house_service.call(house: create(:house, :rebellious)).reason

      expect(reason.kind).to eq(:forbidden)
      expect(Servus::Codes.catalog.kinds.status(reason.kind)).to eq(403)
    end
  end

  describe "a guard's own methods" do
    let(:vault) { create(:vault, gold_dragons: 100) }

    # The guard's arguments schema is checked before the guard is built. A
    # missing argument is a caller bug, raised, not a decline.
    it "raises Servus::InvalidArgumentsError for a missing argument" do
      expect { SufficientGoldGuard.passes?(vault: vault) }
        .to raise_error(Servus::InvalidArgumentsError, /SufficientGoldGuard.*amount/m)
    end

    # A nil the guard would read is refused by the schema, rather than being
    # taken as a pass or surfacing as a NoMethodError inside `verify`.
    it "raises Servus::InvalidArgumentsError when an argument is nil" do
      expect { SufficientGoldGuard.enforce!(vault: nil, amount: 1) }
        .to raise_error(Servus::InvalidArgumentsError, %r{SufficientGoldGuard.*`/vault`}m)
    end

    # The schema lists what the guard takes. An argument it does not list is
    # refused, as a misspelt keyword would be.
    it "raises ArgumentError for an argument its schema does not list" do
      expect { SufficientGoldGuard.passes?(vault: vault, amount: 1, purse: 5) }
        .to raise_error(ArgumentError, "unknown keyword: :purse")
    end

    # A guard is built only by enforce! and passes?, which check its
    # arguments first.
    it "keeps new private" do
      expect { SufficientGoldGuard.new(vault: vault, amount: 1) }.to raise_error(NoMethodError, /private/)
    end

    # `verify` is what enforce! and passes? run; `decline` only ends `verify`,
    # so nothing outside the guard can call it.
    it "keeps decline private" do
      guard = SufficientGoldGuard.send(:new, vault: vault, amount: 1)

      expect(guard).to respond_to(:verify)
      expect(guard).not_to respond_to(:decline)
      expect { guard.decline(:"treasury.insufficient_gold") }.to raise_error(NoMethodError, /private/)
    end
  end
end
