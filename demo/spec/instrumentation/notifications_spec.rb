# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Notifications — what a subscriber can see
# =============================================================================
#
# Features exercised:
#   - call.servus, with every outcome, and with no subscriber
#   - stream.servus
#   - enqueue.servus
#   - emit.servus
#   - Argument filtering applied to notification payloads
#
# -----------------------------------------------------------------------------
# What these are for
# -----------------------------------------------------------------------------
#
# Servus sends ActiveSupport notifications, the same mechanism Rails uses for
# `sql.active_record`. A tracer, a metrics client or an audit log subscribes
# once, in an initializer, and sees every service in the app. No service knows
# it is being watched.
#
# `call.servus` and `enqueue.servus` build no payload until something
# subscribes to them, so an app that never does pays nothing.
#
# -----------------------------------------------------------------------------
# How this file listens
# -----------------------------------------------------------------------------
#
# `ActiveSupport::Notifications.subscribed` subscribes for the length of a
# block, which is what a spec wants. An app would call `.subscribe` once and
# leave it.
RSpec.describe "notifications" do
  let(:house) { create(:house) }
  let(:from_vault) { create(:vault, house: house, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault, gold_dragons: 0) }

  # The payload of every `name` notification sent while the block runs.
  def payloads_of(name, &)
    [].tap do |payloads|
      ActiveSupport::Notifications.subscribed(->(*, payload) { payloads << payload }, name, &)
    end
  end

  def transfer(amount)
    Treasury::TransferGold::Service.call(
      from_vault_id: from_vault.id, to_vault_id: to_vault.id, gold_dragons: amount
    )
  end

  describe "call.servus" do
    it "is sent once around every call" do
      payloads = payloads_of("call.servus") { transfer(10) }

      expect(payloads.size).to eq(1)
    end

    it "carries the service, its arguments and the response" do
      payload = payloads_of("call.servus") { transfer(10) }.first

      expect(payload[:service]).to eq(Treasury::TransferGold::Service)
      expect(payload[:args]).to include(gold_dragons: 10)
      expect(payload[:response]).to be_service_success
    end

    # The outcome says how the call ended without the subscriber having to
    # work it out from the response.
    describe "its outcome" do
      it "is :success for a success" do
        expect(payloads_of("call.servus") { transfer(10) }.first[:outcome]).to eq(:success)
      end

      # An attainted house is refused with failure, not by a guard.
      it "is :failure for a failure" do
        house.update!(attainted: true)

        expect(payloads_of("call.servus") { transfer(10) }.first[:outcome]).to eq(:failure)
      end

      # A guard's failure is an ordinary failure, and reported as one.
      it "is :failure when a guard refused" do
        expect(payloads_of("call.servus") { transfer(99_999) }.first[:outcome]).to eq(:failure)
      end

      # A rescue_from failure is a failure like any other.
      it "is :failure for an exception rescue_from turned into one" do
        payload = payloads_of("call.servus") do
          Treasury::TransferGold::Service.call(from_vault_id: 999_999, to_vault_id: to_vault.id, gold_dragons: 1)
        end.first

        expect(payload[:outcome]).to eq(:failure)
        expect(payload[:response].error.code).to eq(:record_not_found)
      end

      # The call did not return, so there is no response to report.
      it "is :exception when the call raised" do
        payloads = payloads_of("call.servus") do
          transfer(0)
        rescue Servus::InvalidArgumentsError
          nil
        end

        expect(payloads.first[:outcome]).to eq(:exception)
        expect(payloads.first).not_to have_key(:response)
      end
    end

    # Every call gets an id, and names what caused it: here, the call it was
    # made in. They share one correlation id, so a subscriber can rebuild the tree.
    it "carries the call tree: id, causation_id and correlation_id" do
      debtor = create(:vault, gold_dragons: 100)
      bank = create(:vault)
      payloads = payloads_of("call.servus") do
        IronBank::CollectDebt::Service.call(debtor_vault: debtor, bank_vault_id: bank.id, amount: 10)
      end

      expect(payloads.size).to be > 1
      outer = payloads.last
      expect(payloads[0...-1].map { |payload| payload[:causation_id] }).to all(eq(outer[:id]))
      expect(payloads.map { |payload| payload[:correlation_id] }.uniq.size).to eq(1)
    end

    # The same counters as Rails' "ActiveRecord: 1.2ms (5 queries)" line.
    it "carries the database work the call did" do
      payload = payloads_of("call.servus") { transfer(10) }.first

      expect(payload).to include(db_queries: a_value > 0, db_cached_queries: an_instance_of(Integer),
                                 db_runtime_ms: a_value >= 0, duration_ms: a_value > 0)
    end

    # The arguments in a payload go through config.log_filter_parameters, as
    # the ones in the log do. A subscriber that ships payloads to a tracing
    # service does not leak what the log would not.
    it "filters sensitive arguments" do
      secretive = stub_const("NotificationSpec::Secretive", Class.new(ApplicationService) do
        schema arguments: { type: "object", required: %w[token], properties: { token: { "type" => "string" } } }

        def initialize(token:) = @token = token
        def call = success(nil)
      end)

      payload = payloads_of("call.servus") { secretive.call(token: "hunter2") }.first

      expect(payload[:args]).to eq(token: "[FILTERED]")
    end
  end

  describe "stream.servus" do
    # Sent when a read of the stream ends, not when the service is called:
    # that is when there is something to report.
    let(:vault) { create(:vault) }
    let(:stream) { Ledger::StreamEntries::Service.call(vault: vault).data }

    before { create_list(:ledger_entry, 2, vault: vault) }

    it "is not sent by the call" do
      expect(payloads_of("stream.servus") { stream }).to be_empty
    end

    it "carries the service and how many values were written" do
      payload = payloads_of("stream.servus") { stream.to_a }.first

      expect(payload).to include(service: Ledger::StreamEntries::Service, written: 2, error: nil)
    end

    it "carries the error of a stream that failed" do
      payload = payloads_of("stream.servus") { stream.each { vault.update!(sealed: true) } }.first

      expect(payload[:written]).to eq(1)
      expect(payload[:error].code).to eq(:"ledger.vault_sealed")
    end
  end

  describe "enqueue.servus" do
    # Around every call_async. The job in the payload is the enqueued
    # ActiveJob, so a subscriber can record its id and queue.
    it "carries the service, its arguments and the job" do
      payload = payloads_of("enqueue.servus") do
        Ravens::DispatchMessage::Service.call_async(house_id: house.id, message: "Winter is coming")
      end.first

      expect(payload[:service]).to eq(Ravens::DispatchMessage::Service)
      expect(payload[:args]).to include(house_id: house.id)
      expect(payload[:job]).to be_a(Ravens::DispatchMessage::ServiceJob)
      expect(payload[:job].queue_name).to eq("ravens")
    end
  end

  describe "emit.servus" do
    # Around every event the bus emits, whoever emitted it.
    it "carries the payload, and the metadata with the event's name" do
      payload = payloads_of("emit.servus") do
        RavenRequestedEvent.emit(house_id: house.id, message: "Dark wings, dark words")
      end.first

      expect(payload[:metadata].name).to eq(:raven_requested_event)
      expect(payload[:payload]).to include(message: "Dark wings, dark words")
    end

    # One transfer emits several events, and a subscriber sees each.
    it "is sent for each event a service emits" do
      events = payloads_of("emit.servus") { transfer(600) }.map { |payload| payload[:metadata].name }

      expect(events).to include(:gold_transferred_event, :vault_audited_event, :large_transfer_event)
    end
  end
end
