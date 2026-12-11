# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# IronBank::CollectDebt::Service — one service calling others in turn
# =============================================================================
#
# Features exercised:
#   - Each step called with the data of the one before
#   - The first declined response returned as is, so the rest never run
#   - A code in a nested group, named in full
#   - Servus::Response.new(data:) and .new(reason:)
RSpec.describe IronBank::CollectDebt::Service do
  let(:debtor) { create(:vault, gold_dragons: 1_000) }
  let(:bank) { create(:vault, gold_dragons: 0) }

  def collect(amount)
    described_class.call(debtor_vault: debtor, bank_vault_id: bank.id, amount: amount)
  end

  describe "when every step completes" do
    it "moves the gold and records it" do
      result = collect(400)

      expect(result).to be_completed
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

  describe "when a step declines" do
    # The transfer's guard refuses. The service returns the transfer's declined
    # response as is, code and all, before the ledger entry and the final
    # `complete`.
    it "returns that step's decline as its own" do
      result = collect(5_000)

      expect(result).to be_declined(:"treasury.insufficient_gold")
    end

    it "runs none of the steps after it" do
      expect { collect(5_000) }.not_to change(LedgerEntry, :count)
    end
  end

  describe "a code in a nested group" do
    # The service names :"iron_bank.loans.defaulted" in full, whatever
    # namespace it is in.
    it "is named in full by the service" do
      debtor.update!(gold_dragons: 0)

      expect(collect(10)).to be_declined(:"iron_bank.loans.defaulted")
        .with_data(house: debtor.house.name)
    end
  end

  # ---------------------------------------------------------------------------
  # What a step returns
  # ---------------------------------------------------------------------------
  #
  # A Response is completed, with data, or declined, with a reason.
  # `complete` and `decline` build them inside a service; outside one,
  # `Response.new` does. A caller asks `completed?` and reads `data` or
  # `reason`.
  describe Servus::Response do
    let(:completed) { described_class.new(data: { transferred: 5 }) }
    let(:declined) { described_class.new(reason: Servus::Codes.build(:record_not_found)) }

    it "completes when built with data" do
      expect(completed).to be_completed
      expect(completed.data.transferred).to eq(5)
      expect(completed.reason).to be_nil
    end

    it "declines when built with a reason" do
      expect(declined).to be_declined
      expect(declined.reason.code).to eq(:record_not_found)
      expect(declined.data).to be_nil
    end
  end
end
