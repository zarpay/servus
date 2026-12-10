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
#   - Guard.enforce! outside a service, raising Servus::Failure
#   - The catalog code and kind a failed guard carries out to the caller
#   - A guard failure being an ordinary failure
#   - `schema arguments:` on a guard: arguments checked before it is built,
#     and `failure` being private
#
# Guards are mostly tested through a service, because that is where they run:
# `enforce!` ends the running service with the guard's failure, exactly as
# `failure` does, and `Servus::Base.call` returns it.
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
        success(moved: amount)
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
        success(acted: true)
      end
    end)
  end

  describe "SufficientGoldGuard.enforce! from call" do
    let(:vault) { create(:vault, gold_dragons: 100) }

    it "lets the service proceed when the vault holds enough" do
      expect(gold_service.call(vault: vault, amount: 50)).to be_service_success
      expect(vault.reload.gold_dragons).to eq(50)
    end

    it "ends the service when it does not" do
      result = gold_service.call(vault: vault, amount: 500)

      expect(result).to be_service_failure(:"treasury.insufficient_gold")
      expect(vault.reload.gold_dragons).to eq(100)
    end

    # The whole reason this is a guard: the failure carries the code the guard
    # gave `failure`, and the kind the catalog gives that code. A controller
    # answers from those without knowing anything about vaults.
    it "carries its catalog code and kind on the error" do
      error = gold_service.call(vault: vault, amount: 500).error

      expect(error.code).to eq(:"treasury.insufficient_gold")
      expect(error.kind).to eq(:unprocessable)
    end

    # A guard has no message of its own. The catalog entry's message,
    # "Vault holds %{balance} dragons, needs %{needed}", is filled from the
    # data the guard gives `failure`.
    it "fills the catalog message with the guard's data" do
      result = gold_service.call(vault: vault, amount: 500)

      expect(result).to be_service_failure(:"treasury.insufficient_gold")
        .with_message("Vault holds 100 dragons, needs 500")
        .with_data(balance: 100, needed: 500)
    end

    # Nothing marks a guard's failure: it is the failure the service would
    # have returned had it called `failure` with the same code and data.
    it "is an ordinary failure, the same as one the service returns itself" do
      plain = stub_const("GuardSpec::PlainFailure", Class.new(Servus::Base) do
        schema arguments: { type: "object" }

        def call = failure(:"treasury.insufficient_gold", data: { balance: 100, needed: 500 })
      end)

      expect(gold_service.call(vault: vault, amount: 500).error.to_h).to eq(plain.call.error.to_h)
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
          success(vouched: true)
        end

        private

        def vouch!
          LoyalHouseGuard.enforce!(house: house)
        end
      end)
    end

    it "ends the service, which goes no further" do
      expect(service.call(house: create(:house, :rebellious))).to be_service_failure(:disloyal_house)
    end

    it "lets the service carry on when the guard passes" do
      expect(service.call(house: create(:house))).to be_service_success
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
          success(enough: SufficientGoldGuard.passes?(vault: vault, amount: 1),
                  plenty: SufficientGoldGuard.passes?(vault: vault, amount: 10_000))
        end
      end)

      result = checker.call(vault: vault)

      expect(result).to be_service_success
      expect(result.data.to_h).to eq(enough: true, plenty: false)
    end
  end

  # Outside a service there is nothing to end, so enforce! raises the failure,
  # as `error!` does. Useful in a policy object, a job or a console.
  describe "enforce! outside a service" do
    let(:vault) { create(:vault, gold_dragons: 1) }

    it "raises Servus::Failure with the guard's error" do
      expect { SufficientGoldGuard.enforce!(vault: vault, amount: 999) }
        .to raise_service_failure(:"treasury.insufficient_gold", kind: :unprocessable)
    end

    it "raises the Failure subclass of the error's kind, with its status" do
      expect { SufficientGoldGuard.enforce!(vault: vault, amount: 999) }
        .to raise_error(Servus::Failure::Unprocessable) { |failure| expect(failure.status).to eq(422) }
    end

    it "returns nil when the guard passes" do
      expect(SufficientGoldGuard.enforce!(vault: vault, amount: 1)).to be_nil
    end
  end

  describe "LoyalHouseGuard" do
    it "passes for a loyal house" do
      expect(house_service.call(house: create(:house))).to be_service_success
    end

    it "fails for a rebellious one" do
      result = house_service.call(house: create(:house, :rebellious))

      expect(result).to be_service_failure(:disloyal_house)
    end

    # disloyal_house has no message in the catalog. The text below lives in
    # config/locales/en.yml under servus.errors.disloyal_house, not in the
    # guard or the catalog.
    it "resolves its message through I18n with interpolation" do
      house = create(:house, :rebellious, name: "Greyjoy")
      result = house_service.call(house: house)

      expect(result.error.message)
        .to eq("House Greyjoy is rebellious; only loyal houses may move gold")
    end

    # The guard says which code; the catalog says that code is `forbidden`.
    # Nothing in the guard mentions a status.
    it "is forbidden, a kind the catalog gives its code" do
      error = house_service.call(house: create(:house, :rebellious)).error

      expect(error.kind).to eq(:forbidden)
      expect(Servus::Errors.catalog.kinds.status(error.kind)).to eq(403)
    end
  end

  describe "a guard's own methods" do
    let(:vault) { create(:vault, gold_dragons: 100) }

    # The guard's arguments schema is checked before the guard is built. A
    # missing argument is a caller bug, raised, not a failure.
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

    # `verify` is what enforce! and passes? run; `failure` only ends `verify`,
    # so nothing outside the guard can call it.
    it "keeps failure private" do
      guard = SufficientGoldGuard.send(:new, vault: vault, amount: 1)

      expect(guard).to respond_to(:verify)
      expect(guard).not_to respond_to(:failure)
      expect { guard.failure(:"treasury.insufficient_gold") }.to raise_error(NoMethodError, /private/)
    end
  end
end
