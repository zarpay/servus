# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Custom guards
# =============================================================================
#
# Features exercised:
#   - The generated enforce_<name>! / check_<name>? method pair
#   - The catalog code and kind a failed guard carries out to the caller
#   - The catalog message, interpolated with the data block's data
#   - A message the catalog leaves to I18n (servus.errors.<code>)
#   - Servus::Guard.execute! / .execute? called directly
#
# Guards are tested through a service, because that is where they run: a
# failed guard throws `:service_failure` with a failure Response, exactly as
# `failure` does, and `Servus::Base.call` catches it and returns it. Calling
# a guard outside that catch would be testing a mechanism no caller ever sees.
RSpec.describe "custom guards" do
  # A minimal service whose only job is to run one guard. Real services do more,
  # but a focused fixture keeps the assertions about the guard.
  let(:gold_service) do
    stub_const("GuardSpec::MoveGold", Class.new(Servus::Base) do
      schema arguments: { type: "object", required: %w[vault amount] }

      def initialize(vault:, amount:)
        @vault = vault
        @amount = amount
      end

      def call
        enforce_sufficient_gold!(vault: @vault, amount: @amount)
        success(moved: @amount)
      end
    end)
  end

  let(:house_service) do
    stub_const("GuardSpec::ActOnBehalf", Class.new(Servus::Base) do
      schema arguments: { type: "object", required: %w[house] }

      def initialize(house:)
        @house = house
      end

      def call
        enforce_loyal_house!(house: @house)
        success(acted: true)
      end
    end)
  end

  describe "SufficientGoldGuard" do
    let(:vault) { create(:vault, gold_dragons: 100) }

    it "lets the service proceed when the vault holds enough" do
      expect(gold_service.call(vault: vault, amount: 50)).to be_service_success
    end

    it "halts the service when it does not" do
      result = gold_service.call(vault: vault, amount: 500)

      expect(result).to be_service_failure(:"treasury.insufficient_gold").from_guard
    end

    # The whole reason this is a guard: the failure carries the code the guard
    # declared with `error`, and the kind the catalog gives that code. A
    # controller answers from those without knowing anything about vaults.
    it "carries its catalog code and kind on the error" do
      error = gold_service.call(vault: vault, amount: 500).error

      expect(error.code).to eq(:"treasury.insufficient_gold")
      expect(error.kind).to eq(:unprocessable)
      expect(error).to be_guard
    end

    # A guard has no message of its own. The catalog entry's message,
    # "Vault holds %{balance} dragons, needs %{needed}", is filled from the
    # data the guard's `error` block returns.
    it "interpolates the message template from the data block" do
      result = gold_service.call(vault: vault, amount: 500)

      expect(result.error.message).to eq("Vault holds 100 dragons, needs 500")
    end

    # The predicate twin asks the same question without halting anything.
    it "exposes a non-halting predicate" do
      checker = stub_const("GuardSpec::Checker", Class.new(Servus::Base) do
        schema arguments: { type: "object", required: %w[vault] }

        def initialize(vault:)
          @vault = vault
        end

        def call
          success(enough: check_sufficient_gold?(vault: @vault, amount: 1),
                  plenty: check_sufficient_gold?(vault: @vault, amount: 10_000))
        end
      end)

      result = checker.call(vault: vault)

      expect(result).to be_service_success
      expect(result.data.enough).to be(true)
      expect(result.data.plenty).to be(false)
    end

    # Servus::Guard#method_missing reads a kwarg that was given as nil or
    # false as exactly that. So `vault: nil` reaches `test?` as nil, and the
    # guard raises on it: a caller bug surfaces, it is not taken as a pass.
    it "raises rather than silently passing when a required kwarg is nil" do
      expect(SufficientGoldGuard.new(vault: nil, amount: 1).vault).to be_nil

      expect { Servus::Guard.execute?(SufficientGoldGuard, vault: nil, amount: 1) }
        .to raise_error(NoMethodError, /gold_dragons/)
    end
  end

  describe "LoyalHouseGuard" do
    it "passes for a loyal house" do
      expect(house_service.call(house: create(:house))).to be_service_success
    end

    it "fails for a rebellious one" do
      result = house_service.call(house: create(:house, :rebellious))

      expect(result).to be_service_failure(:disloyal_house).from_guard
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
    it "is forbidden rather than the default unprocessable" do
      error = house_service.call(house: create(:house, :rebellious)).error

      expect(error.kind).to eq(:forbidden)
      expect(Servus::Errors.catalog.kinds.status(error.kind)).to eq(403)
    end
  end

  # Guards are usually invoked through the generated methods, but they can be
  # run directly. Useful in a policy object or a controller filter that is not
  # itself a service.
  describe "running a guard directly" do
    it "throws :service_failure with a failure Response from execute!" do
      vault = create(:vault, gold_dragons: 1)

      thrown = catch(:service_failure) do
        Servus::Guard.execute!(SufficientGoldGuard, vault: vault, amount: 999)
        :did_not_throw
      end

      expect(thrown).to be_service_failure(:"treasury.insufficient_gold").from_guard
    end

    # A guard can also be asked for its error without running anything.
    it "builds its error on request" do
      vault = create(:vault, gold_dragons: 1)
      error = SufficientGoldGuard.new(vault: vault, amount: 999).error

      expect(error.to_h).to include(code: :"treasury.insufficient_gold", kind: :unprocessable,
                                    message: "Vault holds 1 dragons, needs 999")
    end

    it "answers with a boolean from execute?" do
      vault = create(:vault, gold_dragons: 100)

      expect(Servus::Guard.execute?(SufficientGoldGuard, vault: vault, amount: 50)).to be(true)
      expect(Servus::Guard.execute?(SufficientGoldGuard, vault: vault, amount: 999)).to be(false)
    end
  end
end
