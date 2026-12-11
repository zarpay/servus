# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# GET /ledger/vaults/:vault_id/entries — sending a stream
# =============================================================================
#
# Features exercised:
#   - stream_body
#   - stream_sse with named events and without, and the sse_events helper
#     for reading its response
#   - A decline part-way through each transport
#   - A decline before the stream starts
#   - A decline part-way through a stream
#
# -----------------------------------------------------------------------------
# One service, two transports
# -----------------------------------------------------------------------------
#
# Both endpoints call Ledger::StreamEntries::Service. The service writes
# hashes; `index` sends them as a JSON document per line and `live` as
# server-sent events.
RSpec.describe "GET /ledger/vaults/:vault_id/entries" do
  include Servus::Testing::StreamHelpers

  let(:vault) { create(:vault) }

  before do
    create(:ledger_entry, vault: vault, direction: "debit", amount: 50, memo: "to Tully")
    create(:ledger_entry, vault: vault, direction: "credit", amount: 20, memo: nil)
  end

  describe "as a response body" do
    before { get "/ledger/vaults/#{vault.id}/entries" }

    it "has the content type the action chose" do
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/x-ndjson")
    end

    it "sends each value through the action's block" do
      entries = response.body.lines.map { |line| JSON.parse(line) }

      expect(entries.pluck("direction", "amount")).to eq([["debit", 50], ["credit", 20]])
    end

    # stream_body sets Last-Modified so that Rack::ETag does not read the
    # whole body to hash it, which would undo the streaming.
    it "is not buffered to compute an ETag" do
      expect(response.headers["Last-Modified"]).to be_present
      expect(response.headers["ETag"]).to be_nil
    end
  end

  describe "as server-sent events" do
    before { get "/ledger/vaults/#{vault.id}/entries/live" }

    it "is an event stream" do
      expect(response.media_type).to eq("text/event-stream")
    end

    # sse_events parses the body into events with `event` and `data`.
    it "sends an event per value" do
      events = sse_events(response)

      expect(events.map(&:event)).to eq(%w[entry entry])
      expect(events.first.data).to include("direction" => "debit", "amount" => 50)
    end
  end

  describe "as server-sent events with no event name" do
    before { get "/ledger/vaults/#{vault.id}/entries/feed" }

    # stream_sse(entries), without `event:`. The frames carry only `data:`.
    it "sends unnamed events" do
      events = sse_events(response)

      expect(events.map(&:event)).to eq([nil, nil])
      expect(events.map { |event| event.data["amount"] }).to eq([50, 20])
    end
  end

  describe "a decline before the stream starts" do
    # Nothing has been sent, so this is an ordinary decline: call_service
    # raises it and ApiController answers with the status of its kind.
    before do
      vault.update!(sealed: true)
      get "/ledger/vaults/#{vault.id}/entries"
    end

    it "is answered like any other decline" do
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body.dig("reason", "code")).to eq("ledger.vault_sealed")
    end
  end

  describe "a decline part-way through" do
    # The vault is sealed after the first entry is read. By then the status
    # has been sent, so it cannot change.
    before do
      allow_any_instance_of(Vault).to receive(:reload).and_wrap_original do |original|
        original.call.tap { |vault| vault.sealed = true if (@reloads = @reloads.to_i + 1) > 1 }
      end
    end

    # Server-sent events have a way to say so: a last event named `decline`.
    describe "as server-sent events" do
      before { get "/ledger/vaults/#{vault.id}/entries/live" }

      it "still answers 200, with what was read before the decline" do
        expect(response).to have_http_status(:ok)
        expect(sse_events(response).map(&:event)).to eq(%w[entry decline])
      end

      it "ends with the reason" do
        expect(sse_events(response).last.data).to include("code" => "ledger.vault_sealed", "kind" => "conflict")
      end
    end

    # The decline event is named even when the values are not.
    describe "as unnamed server-sent events" do
      before { get "/ledger/vaults/#{vault.id}/entries/feed" }

      it "ends with a named decline event" do
        expect(sse_events(response).map(&:event)).to eq([nil, "decline"])
      end
    end

    # A plain body has no such channel. stream_body sends what was written
    # and stops; a format that needs to mark the decline does it in the
    # action, from `stream.reason`.
    describe "as a response body" do
      before { get "/ledger/vaults/#{vault.id}/entries" }

      it "ends the body where the stream ended" do
        expect(response).to have_http_status(:ok)
        expect(response.body.lines.size).to eq(1)
      end
    end
  end
end
