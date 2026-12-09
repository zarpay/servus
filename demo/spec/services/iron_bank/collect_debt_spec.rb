# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# IronBank::CollectDebt::Service — Response#then
# =============================================================================
#
# Features exercised:
#   - Response#then running each step with the data of the one before
#   - The first failure skipping the rest and becoming the service's response
#   - A dotted code used relatively
#   - Servus::Response.new(data:) and .new(error:), which `then` is built on
RSpec.describe IronBank::CollectDebt::Service do
  let(:debtor) { create(:vault, gold_dragons: 1_000) }
  let(:bank) { create(:vault, gold_dragons: 0) }

  def collect(amount)
    described_class.call(debtor_vault: debtor, bank_vault_id: bank.id, amount: amount)
  end

  describe "when every step succeeds" do
    it "moves the gold and records it" do
      result = collect(400)

      expect(result).to be_service_success
      expect(result.data.collected).to eq(400)
      expect(bank.reload.gold_dragons).to eq(400)
    end

    # The second step was given the first step's data: the entry's amount is
    # what the transfer said it moved.
    it "passes each step's data to the next" do
      entry = LedgerEntry.find(collect(400).data.entry_id)

      expect(entry).to have_attributes(vault: debtor, direction: "debit", amount: 400)
    end
  end

  describe "when a step fails" do
    # The transfer's guard refuses. `then` skips the ledger entry and the
    # final `success`, and the transfer's failure is what this service
    # returns, code and all.
    it "returns that step's failure as its own" do
      result = collect(5_000)

      expect(result).to be_service_failure(:"treasury.insufficient_gold").from_guard
    end

    it "runs none of the steps after it" do
      expect { collect(5_000) }.not_to change(LedgerEntry, :count)
    end
  end

  describe "a relative dotted code" do
    # The service wrote :"loans.defaulted" from the IronBank::CollectDebt
    # namespace. It was found at iron_bank.loans.defaulted.
    it "is found under the service's own group" do
      debtor.update!(gold_dragons: 0)

      expect(collect(10)).to be_service_failure(:"iron_bank.loans.defaulted")
        .with_data(house: debtor.house.name)
    end
  end

  # ---------------------------------------------------------------------------
  # What `then` is made of
  # ---------------------------------------------------------------------------
  #
  # A Response is a success with data or a failure with an error. `success`
  # and `failure` build them inside a service; outside one, `Response.new`
  # does.
  describe Servus::Response do
    let(:success) { described_class.new(data: { transferred: 5 }) }
    let(:failure) { described_class.new(error: Servus::Errors.build(:record_not_found)) }

    it "is a success when built with data" do
      expect(success).to be_success
      expect(success.data.transferred).to eq(5)
      expect(success.error).to be_nil
    end

    it "is a failure when built with an error" do
      expect(failure).to be_failure
      expect(failure.error.code).to eq(:record_not_found)
      expect(failure.data).to be_nil
    end

    it "gives a success's data to the block and returns the block's response" do
      doubled = success.then { |data| described_class.new(data: { transferred: data.transferred * 2 }) }

      expect(doubled.data.transferred).to eq(10)
    end

    it "returns a failure untouched, without running the block" do
      expect { |block| failure.then(&block) }.not_to yield_control
      expect(failure.then { success }).to equal(failure)
    end
  end
end
