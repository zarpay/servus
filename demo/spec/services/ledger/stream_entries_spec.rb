# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Ledger::StreamEntries::Service — a stream, read without HTTP
# =============================================================================
#
# Features exercised:
#   - `stream` returning a completed call whose data is a Servus::Stream
#   - The block running when the stream is read, not when the service is called
#   - Servus::Stream as an Enumerable: each, map, first, lazy
#   - `decline` inside a stream block ending the stream, and `stream.reason`
#   - A rescue_from exception raised while streaming
#   - A decline before the stream starts
#
# -----------------------------------------------------------------------------
# Why test a stream without a controller
# -----------------------------------------------------------------------------
#
# spec/requests/ledger_entries_spec.rb shows this service sent over HTTP. But a
# stream is a plain Ruby object: a job, a rake task or another service can read
# it with `each`. Everything a stream promises is visible here, with no
# response in sight.
RSpec.describe Ledger::StreamEntries::Service do
  let(:vault) { create(:vault) }

  let!(:entries) do
    [
      create(:ledger_entry, vault: vault, direction: "debit", amount: 50, memo: "to Tully"),
      create(:ledger_entry, vault: vault, direction: "credit", amount: 20, memo: nil),
      create(:ledger_entry, vault: vault, direction: "debit", amount: 5, memo: "tolls")
    ]
  end

  subject(:result) { described_class.call(vault: vault) }

  let(:stream) { result.data }

  # How many times the block touches the ledger_entries table.
  def ledger_reads(&)
    count = 0
    counter = ->(*, payload) { count += 1 if payload[:sql].include?("ledger_entries") }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &)
    count
  end

  describe "calling the service" do
    it "completes, with a stream as its data" do
      expect(result).to be_completed
      expect(stream).to be_a(Servus::Stream)
    end

    # The block given to `stream` has not run yet. `call` returned as soon as
    # the stream was built, so a stream nobody reads does no work.
    it "reads nothing until the stream is read" do
      expect(ledger_reads { result }).to eq(0)
    end

    it "reads the ledger when the stream is read" do
      result

      expect(ledger_reads { stream.to_a }).to be >= 1
    end
  end

  describe "reading the stream" do
    # The service writes hashes, not JSON. What they become is the reader's
    # decision.
    it "yields each value the service wrote" do
      values = []
      stream.each { |value| values << value }

      expect(values.first).to eq(id: entries.first.id, direction: "debit", amount: 50, memo: "to Tully")
      expect(values.size).to eq(3)
    end

    # A stream is Enumerable, so the whole of that module works on it.
    it "is Enumerable" do
      expect(stream.map { |entry| entry[:amount] }).to eq([50, 20, 5])
      expect(stream.select { |entry| entry[:direction] == "debit" }.size).to eq(2)
    end

    it "has no reason when it ends cleanly" do
      stream.to_a

      expect(stream.reason).to be_nil
    end

    # `first` stops reading once it has what it asked for. The service's block
    # is abandoned where it stood, so the rest of the ledger is never written.
    it "stops early when the reader has had enough" do
      written = []
      allow_any_instance_of(Servus::Stream::Writer).to receive(:<<).and_wrap_original do |original, value|
        written << value
        original.call(value)
      end

      expect(stream.first(1).size).to eq(1)
      expect(written.size).to eq(1)
    end

    it "can be read lazily" do
      amounts = stream.lazy.map { |entry| entry[:amount] }.first(2)

      expect(amounts).to eq([50, 20])
    end
  end

  describe "a decline before the stream starts" do
    # Nothing has been written, so this is an ordinary decline response. The
    # caller never sees a stream at all.
    before { vault.update!(sealed: true) }

    it "is a decline, not a stream" do
      expect(result).to be_declined(:"ledger.vault_sealed")
      expect(result.data).to be_nil
    end
  end

  describe "a decline part-way through" do
    # The vault is sealed while the first entry is being read. The service
    # checks before each entry and calls `decline`.
    let(:read) do
      [].tap do |values|
        stream.each do |value|
          values << value
          vault.update!(sealed: true)
        end
      end
    end

    # The response was a completed call when `call` returned and stays one. The
    # decline belongs to the stream.
    it "keeps what was read before it" do
      expect(read.size).to eq(1)
      expect(result).to be_completed
    end

    it "leaves the decline on stream.reason" do
      read

      expect(stream.reason).to be_a(Servus::Reason)
      expect(stream.reason.code).to eq(:"ledger.vault_sealed")
      expect(stream.reason.kind).to eq(:conflict)
      expect(stream.reason.message).to eq("The ledger of a sealed vault cannot be read")
    end
  end

  describe "an exception part-way through" do
    # The vault is destroyed while the first entry is being read, so the next
    # `vault.reload` raises ActiveRecord::RecordNotFound. ApplicationService
    # declares that exception with rescue_from, and the declaration holds
    # inside a stream too: the stream ends with the decline it maps to.
    let(:read) do
      [].tap do |values|
        stream.each do |value|
          values << value
          Vault.find(vault.id).destroy!
        end
      end
    end

    it "ends the stream with the decline rescue_from declares" do
      expect(read.size).to eq(1)
      expect(stream.reason.code).to eq(:record_not_found)
      expect(stream.reason.cause).to be_a(ActiveRecord::RecordNotFound)
    end
  end

  describe "an exception in the code reading the stream" do
    # rescue_from covers what the service does, not what its reader does. The
    # reader's block runs between two of the service's writes, but an
    # exception it raises is the reader's own: it reaches the reader, even
    # when it is one the service declares, and the stream records no decline.
    it "reaches the reader, not the service's rescue_from" do
      expect { stream.each { raise ActiveRecord::RecordNotFound, "the reader's own" } }
        .to raise_error(ActiveRecord::RecordNotFound, "the reader's own")

      expect(stream.reason).to be_nil
    end
  end
end
