# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# GET /ledger/vaults/:vault_id/entries — sending a stream
# =============================================================================
#
# Features exercised:
#   - stream_body
#   - stream_sse, and the sse_events helper for reading its response
#   - A failure before the stream starts
#   - A failure part-way through a stream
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

  describe "a failure before the stream starts" do
    # Nothing has been sent, so this is an ordinary failure: call_service
    # raises it and ApiController answers with the status of its kind.
    before do
      vault.update!(sealed: true)
      get "/ledger/vaults/#{vault.id}/entries"
    end

    it "is answered like any other failure" do
      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body.dig("error", "code")).to eq("ledger.vault_sealed")
    end
  end

  describe "a failure part-way through" do
    # The vault is sealed after the first entry is read. By then the status
    # has been sent, so the stream ends with an `error` event instead.
    before do
      allow_any_instance_of(Vault).to receive(:reload).and_wrap_original do |original|
        original.call.tap { |vault| vault.sealed = true if (@reloads = @reloads.to_i + 1) > 1 }
      end

      get "/ledger/vaults/#{vault.id}/entries/live"
    end

    it "still answers 200, with what was read before the failure" do
      expect(response).to have_http_status(:ok)
      expect(sse_events(response).map(&:event)).to eq(%w[entry error])
    end

    it "ends with the error" do
      expect(sse_events(response).last.data).to include("code" => "ledger.vault_sealed", "kind" => "conflict")
    end
  end
end
