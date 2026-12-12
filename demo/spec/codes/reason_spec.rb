# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Servus::Reason — what a decline is
# =============================================================================
#
# Features exercised:
#   - Every reader on a reason: code, kind, message, data, entry and cause
#   - matches?, by full code, group and kind:, and what it refuses
#   - to_h and as_json, the shape a controller renders
#   - A code with no message anywhere, and a decline with no code
#
# -----------------------------------------------------------------------------
# A value, not an exception
# -----------------------------------------------------------------------------
#
# `result.reason` is a plain object. Nothing was raised to make it, and nothing
# about it is HTTP: the status belongs to the kind and is looked up when a
# controller needs it. The same reason answers a web request, fails a job and
# reads well in a console.
RSpec.describe Servus::Reason do
  let(:house) { create(:house, name: "Bolton", attainted: true) }
  let(:vault) { create(:vault, house: house) }

  # A decline made with a code and data, by `decline` in the flagship service.
  subject(:reason) do
    Treasury::TransferGold::Service
      .call(from_vault_id: vault.id, to_vault_id: create(:vault).id, gold_dragons: 5)
      .reason
  end

  describe "its readers" do
    it "has the full code the service wrote" do
      expect(reason.code).to eq(:"treasury.house_attainted")
    end

    it "has the kind of its catalog entry" do
      expect(reason.kind).to eq(:attainted)
    end

    it "has a message, filled from its data" do
      expect(reason.message).to eq("House Bolton is attainted and may not move gold")
    end

    # Data is wrapped like a result's, so it reads with methods or keys.
    it "has its data" do
      expect(reason.data.name).to eq("Bolton")
      expect(reason.data[:name]).to eq("Bolton")
    end

    it "has the catalog entry it was made from" do
      expect(reason.entry).to have_attributes(code: :"treasury.house_attainted", kind: :attainted)
      expect(reason.entry.source).to end_with("config/servus/codes/treasury.yml")
    end

    it "has no cause" do
      expect(reason.cause).to be_nil
    end

    it "prints as its code and message" do
      expect(reason.to_s).to eq("treasury.house_attainted: House Bolton is attainted and may not move gold")
    end

    # What a console and a failed expectation show.
    it "inspects as its class, code, kind and message" do
      expect(reason.inspect).to eq(
        '#<Servus::Reason treasury.house_attainted (attainted) "House Bolton is attainted and may not move gold">'
      )
    end
  end

  # ---------------------------------------------------------------------------
  # matches?
  # ---------------------------------------------------------------------------
  #
  # One question with four right answers. It is what `on.decline(...)` in a
  # controller and `be_declined(...)` in a spec both ask.
  describe "#matches?" do
    it "matches its full code" do
      expect(reason.matches?(:"treasury.house_attainted")).to be(true)
    end

    it "matches a group it is in" do
      expect(reason.matches?(:treasury)).to be(true)
    end

    # A kind is asked for by keyword, never in a code's place.
    it "matches its kind, given as kind:" do
      expect(reason.matches?(kind: :attainted)).to be(true)
      expect(reason.matches?(kind: :conflict)).to be(false)
    end

    it "takes a String as readily as a Symbol" do
      expect(reason.matches?("treasury")).to be(true)
    end

    it "matches nothing else" do
      expect(reason.matches?(:ledger)).to be(false)
      expect(reason.matches?(:"treasury.insufficient_gold")).to be(false)
    end

    # The last segment of a code is not a name in the catalog. A name that is
    # neither a code nor a group raises, so a typo in a controller or a spec
    # is found the first time it runs rather than never matching.
    it "raises for its code without the groups" do
      expect { reason.matches?(:house_attainted) }
        .to raise_error(Servus::Codes::UnknownCodeError, /Did you mean :"treasury.house_attainted"/)
    end

    # A group matches whole segments, not prefixes of a name.
    it "raises for part of a group's name" do
      expect { reason.matches?(:treas) }.to raise_error(Servus::Codes::UnknownCodeError)
    end

    it "raises for a kind in a code's place, and says to use kind:" do
      expect { reason.matches?(:attainted) }
        .to raise_error(Servus::Codes::UnknownCodeError, /It is a kind.*match it with kind:/)
    end

    it "raises for a kind nobody declared" do
      expect { reason.matches?(kind: :teapot) }.to raise_error(ArgumentError, /:teapot is not a kind/)
    end
  end

  describe "as a Hash" do
    it "is its code, kind, message and data" do
      expect(reason.to_h).to eq(
        code: :"treasury.house_attainted",
        kind: :attainted,
        message: "House Bolton is attainted and may not move gold",
        data: { name: "Bolton" }
      )
    end

    # What `render json: { reason: reason }` sends.
    it "serializes to JSON the same way" do
      expect(reason.as_json).to eq(
        "code" => "treasury.house_attainted",
        "kind" => "attainted",
        "message" => "House Bolton is attainted and may not move gold",
        "data" => { "name" => "Bolton" }
      )
    end
  end

  describe "a guard's decline" do
    subject(:reason) do
      Treasury::TransferGold::Service
        .call(from_vault_id: create(:vault, gold_dragons: 1).id, to_vault_id: create(:vault).id, gold_dragons: 5)
        .reason
    end

    # Nothing marks it: it is a reason like any other, with the code and data
    # the guard gave `decline`.
    it "is an ordinary reason, with the code and data the guard gave decline" do
      expect(reason).to be_an_instance_of(Servus::Reason)
      expect(reason.code).to eq(:"treasury.insufficient_gold")
      expect(reason.data.to_h).to eq(balance: 1, needed: 5)
    end
  end

  describe "a decline from a rescued exception" do
    subject(:reason) { Citadel::ConsultRecords::Service.call(house_id: 999_999).reason }

    # Nothing about the exception leaks into the message. It is kept whole on
    # `cause`, for a log or an error tracker.
    it "keeps the exception as its cause" do
      expect(reason.cause).to be_a(ActiveRecord::RecordNotFound)
      expect(reason.message).to eq("No such record")
    end
  end

  # iron_bank.frozen has no message in the catalog or in a locale file.
  describe "a code with no message anywhere" do
    subject(:reason) { Servus::Codes.build(:"iron_bank.frozen") }

    it "has its code, its kind and its entry" do
      expect(reason.code).to eq(:"iron_bank.frozen")
      expect(reason.kind).to eq(:locked)
      expect(reason.entry).to be_present
    end

    it "reads as the kind in words when it is given no message" do
      expect(reason.message).to eq("Locked")
    end
  end

  # Every decline names a catalog code; a kind alone is not enough.
  describe "a decline that names only a kind" do
    it "cannot be built" do
      expect { Servus::Codes.build(kind: :conflict, message: "The gates are shut") }
        .to raise_error(ArgumentError)
    end
  end
end
