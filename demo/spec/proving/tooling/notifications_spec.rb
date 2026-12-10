# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Notifications — the payload of every notification, read by real subscribers
# =============================================================================
#
# Features exercised:
#   - call.servus: every key, for a success, a failure, a guard's failure, a
#     rescued exception, an exception and a throw through the call
#   - The call tree: id, causation_id and correlation_id across a nested
#     call, an event and a job
#   - What a subscriber's `start` sees, and what is only set at `finish`
#   - db_queries, db_cached_queries and db_runtime_ms, nested calls included
#   - emit.servus inside call.servus, with metadata that fits the tree
#   - stream.servus after the call, and when the reader raises
#   - enqueue.servus for call_async and set(...).call_async, and the
#     arguments filtered in it
RSpec.describe "Proving::Tooling notifications" do
  let(:herald) { Proving::Tooling::Herald::Service }
  let(:inspect_vault) { Proving::Tooling::InspectVault::Service }
  let(:vault) { create(:vault, gold_dragons: 40) }

  def calls_of(events, service)
    events.select { |event| event.name == "call.servus" && event.payload[:service] == service }
  end

  describe "call.servus" do
    it "carries every documented key for a success" do
      event = servus_notifications("call.servus") { inspect_vault.call(vault: vault.id, needed: 1) }.sole

      expect(event.payload.keys).to contain_exactly(
        :service, :args, :id, :causation_id, :correlation_id, :outcome, :response, :code, :kind,
        :duration_ms, :db_queries, :db_cached_queries, :db_runtime_ms
      )
      expect(event.payload).to include(
        service: inspect_vault, args: { vault: vault.id, needed: 1 }, outcome: :success,
        code: nil, kind: nil, causation_id: nil, db_queries: 1, db_cached_queries: 0
      )
      expect(event.payload[:response]).to be_service_success
    end

    it "measures duration_ms on its own clock, close to the notification's" do
      event = servus_notifications("call.servus") { inspect_vault.call(vault: vault, needed: 1) }.sole

      expect(event.payload[:duration_ms]).to be_a(Float).and be >= 0
      expect(event.payload[:duration_ms]).to be_within(5).of(event.duration)
    end

    it "is :failure with the guard's code and kind" do
      event = servus_notifications("call.servus") { inspect_vault.call(vault: vault, needed: 41) }.sole

      expect(event.payload).to include(outcome: :failure, code: :"proving.tooling.purse_too_light", kind: :unprocessable)
      expect(event.payload[:response].error.data).to eq(held: 40, needed: 41)
    end

    it "is :failure for a guard enforced in a rescue_from block" do
      sealed = create(:vault, :sealed)
      event = servus_notifications("call.servus") { inspect_vault.call(vault: sealed, consult_citadel: true) }.sole

      expect(event.payload).to include(outcome: :failure, code: :"proving.tooling.seal_broken", kind: :conflict)
      expect(event.payload[:exception_object]).to be_nil
    end

    # The keys set when a call returns a response are not set at all when
    # it raises; ActiveSupport adds the exception.
    it "is :exception, with the exception, and no response, for invalid arguments" do
      events = servus_notifications("call.servus") do
        expect { inspect_vault.call(vault: vault, needed: "lots") }.to raise_error(Servus::InvalidArgumentsError)
      end
      payload = events.sole.payload

      expect(payload[:outcome]).to eq(:exception)
      expect(payload[:exception_object]).to be_a(Servus::InvalidArgumentsError)
      expect(payload[:exception]).to eq(["Servus::InvalidArgumentsError", payload[:exception_object].message])
      expect(payload).not_to include(:response, :code, :kind)
      expect(payload[:duration_ms]).to be_a(Float)
    end

    # The guide's outcomes table: ":exception — an exception raised out of
    # the call, or a throw through it". A throw is how Warden's
    # authenticate! and similar libraries leave a block.
    describe "a throw through the call" do
      before do
        service = Class.new(ApplicationService) { def call = throw(:abandon_the_keep) }
        stub_const("Proving::Tooling::Deserter", service)
      end

      def deserter_events
        servus_notifications("call.servus") { catch(:abandon_the_keep) { Proving::Tooling::Deserter.call } }
      end

      context "with logging off" do
        with_servus_config(logging: false)

        it "is :exception, with a duration, and the throw reaches its catch" do
          events = deserter_events

          expect(events.sole.payload[:outcome]).to eq(:exception)
          expect(events.sole.payload[:duration_ms]).to be_a(Float)
        end
      end

      context "with logging on" do
        it "reaches its catch" do
          pending "gem bug: LogSubscriber#log_outcome calls payload[:response].error for an :exception outcome with no exception_object, raising NoMethodError"

          expect(deserter_events.sole.payload[:outcome]).to eq(:exception)
        end
      end
    end

    describe "the call tree" do
      let(:events) do
        servus_notifications("call.servus", "emit.servus") do
          herald.call(vault_id: vault.id, proclamation: "The King is dead")
        end
      end
      let(:outer) { calls_of(events, herald).sole.payload }
      let(:inner) { calls_of(events, inspect_vault).sole.payload }
      let(:emit)  { events.find { |event| event.name == "emit.servus" }.payload }

      it "gives every call its own id" do
        expect([outer[:id], inner[:id]]).to all(be_present)
        expect(outer[:id]).not_to eq(inner[:id])
      end

      it "makes the outer call the inner call's cause" do
        expect(outer[:causation_id]).to be_nil
        expect(inner[:causation_id]).to eq(outer[:id])
      end

      it "shares one correlation id" do
        expect(inner[:correlation_id]).to eq(outer[:correlation_id])
        expect(outer[:correlation_id]).to be_present
      end

      it "makes the emitting call the event's cause, in the same correlation" do
        metadata = emit[:metadata]

        expect(metadata.causation_id).to eq(outer[:id])
        expect(metadata.correlation_id).to eq(outer[:correlation_id])
        expect(metadata.name).to eq(:proclamation_read_event)
        expect(emit[:payload]).to eq(vault_id: vault.id, proclamation: "The King is dead")
      end

      # A nested call ends before the call around it.
      it "sends the nested call's notification first" do
        names = events.map { |event| event.name == "emit.servus" ? :emit : event.payload[:service] }

        expect(names).to eq([inspect_vault, :emit, herald])
      end

      it "counts the nested call's queries in the outer call's" do
        expect(inner[:db_queries]).to eq(1)
        expect(outer[:db_queries]).to be >= inner[:db_queries]
        expect(outer[:db_runtime_ms]).to be >= inner[:db_runtime_ms]
      end

      it "starts a new correlation for each call made outside any context" do
        again = servus_notifications("call.servus") { herald.call(vault_id: vault.id, proclamation: "Again") }

        expect(calls_of(again, herald).sole.payload[:correlation_id]).not_to eq(outer[:correlation_id])
      end

      it "takes the correlation id of a context around it" do
        again = servus_notifications("call.servus") do
          Servus.with_context(correlation_id: "kings-landing-1") { herald.call(vault_id: vault.id, proclamation: "Again") }
        end

        expect(again.map { |event| event.payload[:correlation_id] }).to all(eq("kings-landing-1"))
      end
    end

    # A subscriber object gets `start` before the call runs and `finish`
    # after. The ids are there from the start; the outcome only at the end.
    describe "a subscriber's start and finish" do
      let(:subscriber) do
        Class.new do
          attr_reader :at_start, :at_finish

          def start(_name, _id, payload) = (@at_start = payload.dup)
          def finish(_name, _id, payload) = (@at_finish = payload.dup)
        end.new
      end

      before do
        subscription = ActiveSupport::Notifications.subscribe("call.servus", subscriber)
        inspect_vault.call(vault: vault, needed: 1)
        ActiveSupport::Notifications.unsubscribe(subscription)
      end

      it "sees the service, the arguments and the ids at start" do
        expect(subscriber.at_start).to include(:service, :args, :id, :causation_id, :correlation_id)
        expect(subscriber.at_start[:id]).to eq(subscriber.at_finish[:id])
      end

      it "sees no outcome yet at start, only its placeholder" do
        expect(subscriber.at_start[:outcome]).to eq(:exception)
        expect(subscriber.at_start).not_to include(:response, :duration_ms, :db_queries)
      end

      it "sees the outcome, response and timings at finish" do
        expect(subscriber.at_finish).to include(outcome: :success)
        expect(subscriber.at_finish).to include(:response, :duration_ms, :db_queries)
      end
    end

    it "counts the queries the query cache answered" do
      event = ActiveRecord::Base.cache do
        servus_notifications("call.servus") do
          service = Class.new(ApplicationService) { def call = success(a: Vault.where(id: 1).to_a.size + Vault.where(id: 1).to_a.size) }
          stub_const("Proving::Tooling::Repeater", service)
          Proving::Tooling::Repeater.call
        end.sole
      end

      expect(event.payload[:db_cached_queries]).to eq(1)
      expect(event.payload[:db_queries]).to eq(2)
    end
  end

  describe "emit.servus" do
    it "is sent inside the emitting call's call.servus" do
      spans = []
      callback = ->(name, started, finished, _id, payload) { spans << [name, payload[:service], started, finished] }

      ActiveSupport::Notifications.subscribed(callback, /\A(call|emit)\.servus\z/) do
        herald.call(vault_id: vault.id, proclamation: "Hear me")
      end

      _, _, call_started, call_finished = spans.find { |name, service, *| name == "call.servus" && service == herald }
      _, _, emit_started, emit_finished = spans.find { |name, *| name == "emit.servus" }

      expect(emit_started).to be >= call_started
      expect(emit_finished).to be <= call_finished
    end

    it "is sent once for an Event class's own emit, outside any call" do
      events = servus_notifications("emit.servus", "call.servus") do
        Proving::Tooling::ProclamationReadEvent.emit(vault_id: vault.id, proclamation: "Alone")
      end

      expect(events.map(&:name)).to eq(["emit.servus"])
      expect(events.sole.payload[:metadata].causation_id).to be_nil
      expect(events.sole.payload[:metadata].correlation_id).to be_present
    end

    it "is not sent for an event whose payload breaks its schema" do
      events = servus_notifications("emit.servus") do
        expect { Proving::Tooling::ProclamationReadEvent.emit(vault_id: vault.id) }.to raise_error(Servus::InvalidEventError)
      end

      expect(events).to be_empty
    end
  end

  describe "stream.servus" do
    let(:sealed) { create(:vault, :sealed) }

    it "is sent when the stream is read, after call.servus" do
      events = servus_notifications("call.servus", "stream.servus") do
        stream = Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id]).data
        stream.to_a
      end

      expect(events.map(&:name)).to eq(%w[call.servus stream.servus])
      expect(events.last.payload).to eq(service: Proving::Tooling::CountCoins::Service, written: 1, error: nil)
    end

    it "carries the guard's error of a stream that failed" do
      event = servus_notifications("stream.servus") do
        Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id, sealed.id]).data.to_a
      end.sole

      expect(event.payload[:written]).to eq(1)
      expect(event.payload[:error].code).to eq(:"proving.tooling.seal_broken")
    end

    # The guide: "exception, exception_object: set by ActiveSupport when
    # reading raises". The stream carries a reader's exception out of the
    # notification with a throw, so ActiveSupport never sees it.
    it "carries the exception of a reader that raised, and no count" do
      pending "gem bug: stream.servus has no exception_object when the reader raises (the exception is thrown past the notification)"

      stream = Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id]).data

      event = servus_notifications("stream.servus") do
        expect { stream.each { raise IOError, "the client hung up" } }.to raise_error(IOError)
      end.sole

      expect(event.payload[:exception_object]).to be_a(IOError)
      expect(event.payload).not_to include(:written)
    end

    it "is sent once per read" do
      stream = Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id]).data

      events = servus_notifications("stream.servus") { 3.times { stream.to_a } }

      expect(events.size).to eq(3)
    end
  end

  describe "enqueue.servus" do
    let(:args) { { vault_id: vault.id, proclamation: "Winter", seal_password: "hodor" } }

    it "carries the service, the filtered arguments and the job" do
      event = servus_notifications("enqueue.servus") { herald.call_async(**args) }.sole

      expect(event.payload[:service]).to eq(herald)
      expect(event.payload[:args]).to eq(vault_id: vault.id, proclamation: "Winter", seal_password: "[FILTERED]")
      expect(event.payload[:job]).to be_a(Proving::Tooling::Herald::ServiceJob)
      expect(event.payload[:job].arguments).to eq([args])
    end

    it "is sent for set(...).call_async, and the job has the options" do
      event = servus_notifications("enqueue.servus") { herald.set(queue: :heralds, priority: 3).call_async(**args) }.sole

      expect(event.payload[:job].queue_name).to eq("heralds")
      expect(event.payload[:job].priority).to eq(3)
    end

    it "is sent once per job a reaction enqueues" do
      events = servus_notifications("enqueue.servus") do
        Treasury::TransferGold::Service.call(from_vault_id: create(:vault, gold_dragons: 1_000).id, to_vault_id: vault.id, gold_dragons: 600)
      end

      expect(events).not_to be_empty
      expect(events.map { |event| event.payload[:service] }).to all(be < Servus::Base)
    end

    # call_async does not check the arguments: the job does, when it runs
    # the service. The async guide does not promise a check at enqueue.
    it "is sent for arguments the schema refuses, which raise when the job runs" do
      events = servus_notifications("enqueue.servus") { herald.call_async(vault_id: "x", proclamation: "Winter") }

      expect(events.size).to eq(1)
      expect { perform_enqueued_jobs }.to raise_error(Servus::InvalidArgumentsError)
    end

    # The job runs the service in the context it was enqueued in: the same
    # correlation, and the enqueuing call as its cause.
    it "carries the context to the job's call" do
      vault_id = vault.id
      enqueuer = Class.new(ApplicationService) do
        define_method(:call) do
          Proving::Tooling::Herald::Service.call_async(vault_id: vault_id, proclamation: "Later")
          success(nil)
        end
      end
      stub_const("Proving::Tooling::Enqueuer", enqueuer)

      events = servus_notifications("call.servus") do
        perform_enqueued_jobs { Proving::Tooling::Enqueuer.call }
      end
      enqueuing = calls_of(events, Proving::Tooling::Enqueuer).sole.payload
      job_call  = calls_of(events, herald).sole.payload

      expect(job_call[:correlation_id]).to eq(enqueuing[:correlation_id])
      expect(job_call[:causation_id]).to eq(enqueuing[:id])
    end
  end
end
