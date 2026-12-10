# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# IronBank::Loans::Request::Service — codes in a nested group, and messages
# =============================================================================
#
# Features exercised:
#   - A full code in a group inside a group, matched by either group
#   - The four sources of a message, and which wins
#   - A message resolved in the reader's locale, when it is read
#   - A service's `failure:` schema checked alongside the catalog's data schema
RSpec.describe IronBank::Loans::Request::Service do
  let(:house) { create(:house, name: "Stark") }

  it "lends what is within the limit" do
    result = described_class.call(house: house, amount: 500)

    expect(result).to be_service_success
    expect(result.data.lent).to eq(500)
  end

  describe "a code in a nested group" do
    subject(:error) { described_class.call(house: house, amount: 20_000).error }

    # The service names :"iron_bank.loans.declined" in full: the path through
    # both groups to the entry.
    it "is named by its full code" do
      expect(error.code).to eq(:"iron_bank.loans.declined")
      expect(error.kind).to eq(:payment_required)
    end

    # A group matches every code under it, however deep. iron_bank.frozen
    # sits in the outer group only.
    it "matches its inner group and its outer group" do
      expect(error).to be_matches(:"iron_bank.loans")
      expect(error).to be_matches(:iron_bank)

      house.update!(attainted: true)
      frozen = described_class.call(house: house, amount: 5).error

      expect(frozen.code).to eq(:"iron_bank.frozen")
      expect(frozen).to be_matches(:iron_bank)
      expect(frozen).not_to be_matches(:"iron_bank.loans")
    end
  end

  # ---------------------------------------------------------------------------
  # Where a message comes from
  # ---------------------------------------------------------------------------
  #
  # The first of these that exists is used:
  #
  #   1. `message:` given to `failure`
  #   2. The I18n key servus.errors.<code>
  #   3. The catalog entry's `message`
  #   4. The kind in words
  describe "the message" do
    # 1. The service passes `message:` when there is a plea.
    it "is the one given to failure, when there is one" do
      result = described_class.call(house: house, amount: 20_000, plea: "Winter is coming")

      expect(result.error.message).to eq("The Iron Bank is unmoved by 'Winter is coming'")
    end

    # 2. iron_bank.loans.declined has no message in the catalog. The one in
    #    config/locales/en.yml is used, filled from the failure's data.
    it "comes from I18n, interpolated with the failure's data" do
      result = described_class.call(house: house, amount: 20_000)

      expect(result.error.message).to eq("The Iron Bank will not lend 20000 dragons to House Stark")
    end

    # Still 2. iron_bank.loans.defaulted has a message in the catalog AND in
    # the locale file. I18n is asked first.
    it "prefers I18n to the catalog entry's message" do
      error = Servus::Errors.build(:"iron_bank.loans.defaulted", data: { house: "Greyjoy" })

      expect(error.entry.message).to eq("House %{house} has defaulted")
      expect(error.message).to eq("House Greyjoy has defaulted. The Iron Bank will have its due.")
    end

    # 3. ledger.vault_sealed has a message only in the catalog.
    it "is the catalog entry's when I18n has none" do
      expect(Servus::Errors.build(:"ledger.vault_sealed").message)
        .to eq("The ledger of a sealed vault cannot be read")
    end

    # 4. iron_bank.frozen has no message anywhere. Its kind is `locked`.
    it "is the kind in words when there is no message at all" do
      house.update!(attainted: true)

      expect(described_class.call(house: house, amount: 5).error.message).to eq("Locked")
    end

    # The message is not built when the service fails. It is resolved each
    # time it is read, so one error reads differently to different readers.
    it "is resolved in the reader's locale, when it is read" do
      error = described_class.call(house: house, amount: 20_000).error

      expect(I18n.with_locale(:es) { error.message })
        .to eq("El Banco de Hierro no prestará 20000 dragones a la Casa Stark")
      expect(error.message).to start_with("The Iron Bank will not lend")
    end

    # The description is a note for the team. It is on the entry and is never
    # a message.
    it "is never the entry's description" do
      error = described_class.call(house: house, amount: 20_000).error

      expect(error.entry.description).to eq("The bank will not lend this much to this house.")
      expect(error.to_h.values).not_to include(error.entry.description)
    end
  end

  # ---------------------------------------------------------------------------
  # Two schemas, one failure
  # ---------------------------------------------------------------------------
  #
  # The catalog entry requires `amount`. The service's own failure schema
  # lists its codes, and requires `house` for the Iron Bank's own. Both are checked, and the error says which was broken.
  describe "failure data" do
    it "satisfies the catalog entry and the service's failure schema" do
      result = described_class.call(house: house, amount: 20_000)

      expect(result).to be_service_failure(:"iron_bank.loans.declined").with_data(house: "Stark", amount: 20_000)
    end

    it "is refused when it breaks the catalog entry's data schema" do
      broken = stub_const("IronBank::Loans::NoAmount::Service", Class.new(described_class) do
        def call = failure(:"iron_bank.loans.declined", data: { house: "Stark" })
      end)

      expect { broken.call(house: house, amount: 1) }
        .to raise_error(Servus::InvalidResultError, /Invalid data for error iron_bank\.loans\.declined/)
    end

    it "is refused when it breaks the service's failure schema" do
      broken = stub_const("IronBank::Loans::NoHouse::Service", Class.new(described_class) do
        def call = failure(:"iron_bank.loans.declined", data: { amount: 1 })
      end)

      expect { broken.call(house: house, amount: 1) }
        .to raise_error(Servus::InvalidResultError, %r{Invalid failure iron_bank\.loans\.declined .*`/data`})
    end

    it "is refused for a code the failure schema does not list" do
      broken = stub_const("IronBank::Loans::Frozen::Service", Class.new(described_class) do
        def call = failure(:"treasury.vault_sealed")
      end)

      expect { broken.call(house: house, amount: 1) }
        .to raise_error(Servus::InvalidResultError, %r{Invalid failure treasury\.vault_sealed .*`/code`})
    end

    # The house rule is only for the Iron Bank's own codes, so the failures
    # ApplicationService shares, which carry no house, still pass.
    it "lets through a listed shared failure that carries no house" do
      expect(described_class.call(house: 999_999, amount: 1)).to be_service_failure(:record_not_found)
    end

    # A spec that stubs this service builds the failure it would return. The
    # error is built from the catalog, so its kind and message are the real ones.
    it "is what servus_failure_response builds for a stub" do
      stand_in = servus_failure_response(:"iron_bank.loans.declined", data: { house: "Stark", amount: 20_000 })

      expect(stand_in).to be_service_failure(:"iron_bank.loans.declined").with_data(house: "Stark", amount: 20_000)
      expect(stand_in.error.kind).to eq(:payment_required)
      expect(stand_in.error.message).to eq("The Iron Bank will not lend 20000 dragons to House Stark")
    end
  end
end
