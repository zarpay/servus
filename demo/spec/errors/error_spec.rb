# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Servus::Error — what a failure is
# =============================================================================
#
# Features exercised:
#   - Every reader on an error: code, kind, message, data, entry, cause, guard?
#   - matches?, by full code, short code, group and kind
#   - to_h and as_json, the shape a controller renders
#   - A failure that names only a kind
#
# -----------------------------------------------------------------------------
# A value, not an exception
# -----------------------------------------------------------------------------
#
# `result.error` is a plain object. Nothing was raised to make it, and nothing
# about it is HTTP: the status belongs to the kind and is looked up when a
# controller needs it. The same error answers a web request, fails a job and
# reads well in a console.
RSpec.describe Servus::Error do
  let(:house) { create(:house, name: "Bolton", attainted: true) }
  let(:vault) { create(:vault, house: house) }

  # A failure made with a code and data, by `failure!` in the flagship service.
  subject(:error) do
    Treasury::TransferGold::Service
      .call(from_vault_id: vault.id, to_vault_id: create(:vault).id, gold_dragons: 5)
      .error
  end

  describe "its readers" do
    it "has the full code, whatever short form the service wrote" do
      expect(error.code).to eq(:"treasury.house_attainted")
    end

    it "has the kind of its catalog entry" do
      expect(error.kind).to eq(:attainted)
    end

    it "has a message, filled from its data" do
      expect(error.message).to eq("House Bolton is attainted and may not move gold")
    end

    # Data is wrapped like a result's, so it reads with methods or keys.
    it "has its data" do
      expect(error.data.name).to eq("Bolton")
      expect(error.data[:name]).to eq("Bolton")
    end

    it "has the catalog entry it was made from" do
      expect(error.entry).to have_attributes(code: :"treasury.house_attainted", kind: :attainted)
      expect(error.entry.source).to end_with("config/servus/errors/treasury.yml")
    end

    it "is not a guard's failure, and has no cause" do
      expect(error).not_to be_guard
      expect(error.cause).to be_nil
    end

    it "prints as its code and message" do
      expect(error.to_s).to eq("treasury.house_attainted: House Bolton is attainted and may not move gold")
    end

    # What a console and a failed expectation show.
    it "inspects as its class, code, kind and message" do
      expect(error.inspect).to eq(
        '#<Servus::Error treasury.house_attainted (attainted) "House Bolton is attainted and may not move gold">'
      )
    end
  end

  # ---------------------------------------------------------------------------
  # matches?
  # ---------------------------------------------------------------------------
  #
  # One question with four right answers. It is what `on.failure(...)` in a
  # controller and `be_service_failure(...)` in a spec both ask.
  describe "#matches?" do
    it "matches its full code" do
      expect(error.matches?(:"treasury.house_attainted")).to be(true)
    end

    it "matches its code without the groups" do
      expect(error.matches?(:house_attainted)).to be(true)
    end

    it "matches a group it is in" do
      expect(error.matches?(:treasury)).to be(true)
    end

    it "matches its kind" do
      expect(error.matches?(:attainted)).to be(true)
    end

    it "takes a String as readily as a Symbol" do
      expect(error.matches?("treasury")).to be(true)
    end

    it "matches nothing else" do
      expect(error.matches?(:ledger)).to be(false)
      expect(error.matches?(:attainted_house)).to be(false)
      expect(error.matches?(:conflict)).to be(false)
    end

    # A group matches whole segments, not prefixes of a name.
    it "does not match part of a group's name" do
      expect(error.matches?(:treas)).to be(false)
    end
  end

  describe "as a Hash" do
    it "is its code, kind, message and data" do
      expect(error.to_h).to eq(
        code: :"treasury.house_attainted",
        kind: :attainted,
        message: "House Bolton is attainted and may not move gold",
        data: { name: "Bolton" }
      )
    end

    # What `render json: { error: error }` sends.
    it "serializes to JSON the same way" do
      expect(error.as_json).to eq(
        "code" => "treasury.house_attainted",
        "kind" => "attainted",
        "message" => "House Bolton is attainted and may not move gold",
        "data" => { "name" => "Bolton" }
      )
    end
  end

  describe "a guard's failure" do
    subject(:error) do
      Treasury::TransferGold::Service
        .call(from_vault_id: create(:vault, gold_dragons: 1).id, to_vault_id: create(:vault).id, gold_dragons: 5)
        .error
    end

    it "says so" do
      expect(error).to be_guard
      expect(error.code).to eq(:"treasury.insufficient_gold")
    end
  end

  describe "a failure from a rescued exception" do
    subject(:error) { Citadel::ConsultRecords::Service.call(house_id: 999_999).error }

    # Nothing about the exception leaks into the message. It is kept whole on
    # `cause`, for a log or an error tracker.
    it "keeps the exception as its cause" do
      expect(error.cause).to be_a(ActiveRecord::RecordNotFound)
      expect(error.message).to eq("No such record")
    end
  end

  describe "a failure that names only a kind" do
    subject(:error) { Servus::Errors.build(kind: :conflict, message: "The gates are shut") }

    # With no catalog entry, the kind stands in for the code.
    it "has its kind as its code, and no entry" do
      expect(error.code).to eq(:conflict)
      expect(error.kind).to eq(:conflict)
      expect(error.entry).to be_nil
    end

    it "reads as the kind in words when it is given no message" do
      expect(Servus::Errors.build(kind: :rate_limited).message).to eq("Rate limited")
    end
  end
end
