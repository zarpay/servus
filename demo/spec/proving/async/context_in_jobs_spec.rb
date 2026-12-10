# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Context through jobs — Servus.with_context, carried and default contexts
# =============================================================================
#
# Proving::Async::Herald::Service returns Servus.context as its result, so
# each example can see the context a job's service ran in. Jobs run on the
# :test adapter with perform_enqueued_jobs, from JSON as a queue backend runs
# them, and inline.
#
# The app's config.default_context (config/initializers/servus.rb) gives a job
# with no carried context `via: "job"` and Current.house as the actor. Some
# examples change it, and put it back afterwards.
RSpec.describe "Proving::Async context in jobs" do
  let(:house) { create(:house, name: "Glover") }
  let(:actor) { "gid://demo/House/#{house.id}" }

  before { Proving::Async::Herald::Service }

  # The context each Herald call ran in, in the order they ran.
  def herald_contexts(&)
    record_calls(&)
      .select { |call| call.service == Proving::Async::Herald::Service }
      .map { |call| call.response.data.context.to_h }
  end

  describe "a job enqueued in Servus.with_context" do
    def enqueue_herald
      Servus.with_context(actor: actor, correlation_id: "muster-1", reason: "war") do
        Proving::Async::Herald::Service.call_async(house: house)
      end
    end

    it "carries the context in the job" do
      enqueue_herald

      expect(enqueued_jobs.sole["servus_context"]).to eq(
        "correlation_id" => "muster-1", "causation_id" => nil, "actor" => actor, "attributes" => { "reason" => "war" }
      )
    end

    it "runs its service in that context under perform_enqueued_jobs" do
      contexts = herald_contexts do
        enqueue_herald
        perform_enqueued_jobs
      end

      expect(contexts.sole).to include(correlation_id: "muster-1", actor: actor, attributes: { reason: "war" })
    end

    it "runs its service in that context from JSON, as a queue backend does" do
      enqueue_herald

      contexts = herald_contexts { execute_as_a_worker_would(enqueued_jobs.sole) }

      expect(contexts.sole).to include(correlation_id: "muster-1", actor: actor, attributes: { reason: "war" })
    end

    it "runs its service in that context inline", :inline_jobs do
      contexts = herald_contexts { enqueue_herald }

      expect(contexts.sole).to include(correlation_id: "muster-1", actor: actor, attributes: { reason: "war" })
    end

    # The block has ended when the worker runs the job. The job brings the
    # context with it; nothing around perform_enqueued_jobs supplies it.
    it "does not need the block around the worker" do
      enqueue_herald
      expect(Servus.context.correlation_id).to be_nil

      contexts = herald_contexts { perform_enqueued_jobs }

      expect(contexts.sole[:correlation_id]).to eq("muster-1")
    end

    it "is not overridden by a context around the worker" do
      enqueue_herald

      contexts = herald_contexts do
        Servus.with_context(actor: "gid://demo/House/0", correlation_id: "worker") { perform_enqueued_jobs }
      end

      expect(contexts.sole).to include(correlation_id: "muster-1", actor: actor)
    end

    # The context was carried, so config.default_context is not run for it,
    # and its `via: "job"` is not added.
    it "does not run config.default_context" do
      contexts = herald_contexts do
        enqueue_herald
        perform_enqueued_jobs
      end

      expect(contexts.sole[:attributes]).not_to have_key(:via)
    end

    it "makes a new id the correlation when with_context names none" do
      Servus.with_context(actor: actor) { Proving::Async::Herald::Service.call_async(house: house) }

      expect(enqueued_jobs.sole["servus_context"]["correlation_id"]).to match(/\A\h{8}-/)
    end

    it "carries the merged attributes of nested blocks, and the inner actor" do
      Servus.with_context(actor: "gid://demo/House/1", realm: "north", reason: "war") do
        Servus.with_context(actor: actor, reason: "feast") do
          Proving::Async::Herald::Service.call_async(house: house)
        end
      end

      expect(enqueued_jobs.sole["servus_context"])
        .to include("actor" => actor, "attributes" => { "realm" => "north", "reason" => "feast" })
    end
  end

  describe "a job enqueued by a service" do
    # The first Herald sends the next one with call_async from inside its own
    # call, and that one the next. Each job's call has the call that enqueued
    # it as its cause.
    #
    # perform_enqueued_jobs with a block runs each job as it is enqueued, so
    # a job's call ends before the call that enqueued it: the calls are
    # followed by their ids, not by the order they ended in.
    it "has the enqueuing call as the cause of its call, all in one correlation" do
      calls = record_calls do
        Servus.with_context(correlation_id: "heralds") do
          perform_enqueued_jobs { Proving::Async::Herald::Service.call(house: house, onward: 2) }
        end
      end
      first = calls.find { |call| call.causation_id.nil? }
      second = calls.find { |call| call.causation_id == first.id }
      third = calls.find { |call| call.causation_id == second.id }

      expect(calls.map(&:correlation_id).uniq).to eq(["heralds"])
      expect([first, second, third]).to all(be_present)
      expect(calls.size).to eq(3)
    end

    it "carries the enqueuing call's id as the job's causation_id" do
      calls = record_calls { Proving::Async::Herald::Service.call(house: house, onward: 1) }

      expect(enqueued_jobs.sole["servus_context"]["causation_id"]).to eq(calls.sole.id)
    end

    # Inside a service, Servus.context.causation_id is the id of the call that
    # is running: the service's own call, also in a job. The call that
    # enqueued the job is that call's causation_id in call.servus.
    it "shows the running call's own id as Servus.context.causation_id inside the job's service" do
      calls = record_calls do
        perform_enqueued_jobs { Proving::Async::Herald::Service.call(house: house, onward: 1) }
      end
      first_call = calls.find { |call| call.causation_id.nil? }
      job_call = (calls - [first_call]).sole

      expect(job_call.response.data.context[:causation_id]).to eq(job_call.id)
      expect(job_call.causation_id).to eq(first_call.id)
    end
  end

  describe "a job enqueued outside any context" do
    it "carries an empty context" do
      Proving::Async::Herald::Service.call_async(house: house)

      expect(enqueued_jobs.sole["servus_context"])
        .to eq("correlation_id" => nil, "causation_id" => nil, "actor" => nil, "attributes" => {})
    end

    context "with the app's config.default_context" do
      it "runs in it, with the job id as its correlation id" do
        Proving::Async::Herald::Service.call_async(house: house)
        job_id = enqueued_jobs.sole["job_id"]

        contexts = herald_contexts { perform_enqueued_jobs }

        expect(contexts.sole).to include(correlation_id: job_id, actor: nil, attributes: { via: "job" })
      end

      it "runs in it from JSON too" do
        Proving::Async::Herald::Service.call_async(house: house)
        job = enqueued_jobs.sole

        contexts = herald_contexts { execute_as_a_worker_would(job) }

        expect(contexts.sole).to include(correlation_id: job["job_id"], attributes: { via: "job" })
      end
    end

    context "with a default_context that names an actor and a correlation id" do
      around do |example|
        with_servus_config(default_context: -> { { actor: "gid://demo/Scheduler/1", correlation_id: "nightly-#{job_id}", queue: queue_name } }) do
          example.run
        end
      end

      # The lambda runs inside the job, so it can read the job's own methods.
      it "uses what the lambda returns, read inside the job" do
        Proving::Async::Herald::Service.call_async(house: house)
        job_id = enqueued_jobs.sole["job_id"]

        contexts = herald_contexts { perform_enqueued_jobs }

        expect(contexts.sole).to include(
          actor: "gid://demo/Scheduler/1", correlation_id: "nightly-#{job_id}", attributes: { queue: "heralds" }
        )
      end
    end

    context "with a default_context that returns nil" do
      around { |example| with_servus_config(default_context: -> {}) { example.run } }

      it "runs with the job id as its correlation id and nothing else" do
        Proving::Async::Herald::Service.call_async(house: house)
        job_id = enqueued_jobs.sole["job_id"]

        contexts = herald_contexts { perform_enqueued_jobs }

        expect(contexts.sole).to include(correlation_id: job_id, actor: nil, attributes: {})
      end
    end

    context "with no default_context" do
      around { |example| with_servus_config(default_context: nil) { example.run } }

      # Nothing names the job id; the call starts a correlation of its own.
      it "starts a new correlation, which is not the job id" do
        Proving::Async::Herald::Service.call_async(house: house)
        job_id = enqueued_jobs.sole["job_id"]

        contexts = herald_contexts { perform_enqueued_jobs }

        expect(contexts.sole[:correlation_id]).to be_present
        expect(contexts.sole[:correlation_id]).not_to eq(job_id)
        expect(contexts.sole).to include(actor: nil, attributes: {})
      end
    end

    context "with a default_context that raises" do
      around { |example| with_servus_config(default_context: -> { raise KeyError, "no lord of the castle" }) { example.run } }

      it "fails the job before the service runs" do
        Proving::Async::Herald::Service.call_async(house: house)

        calls = record_calls { expect { perform_enqueued_jobs }.to raise_error(KeyError, "no lord of the castle") }

        expect(calls).to be_empty
      end

      it "is not run for a job that carried a context" do
        Servus.with_context(correlation_id: "carried") { Proving::Async::Herald::Service.call_async(house: house) }

        expect { perform_enqueued_jobs }.not_to raise_error
      end
    end
  end

  describe "a job enqueued during a request", type: :request do
    # POST /proving/async/heralds enqueues a Herald with call_async. The
    # action ran in the app's default context (the acting house, the request
    # id, via: "api"), and the job carries it to the worker.
    it "carries the request's context to the worker" do
      post "/proving/async/heralds",
           params: { house_id: house.id }, headers: { "X-House-Id" => house.id.to_s, "X-Request-Id" => "req-herald" },
           as: :json
      expect(response).to have_http_status(:accepted)

      contexts = herald_contexts { perform_enqueued_jobs }

      expect(contexts.sole).to include(
        correlation_id: "req-herald", actor: house.to_global_id.to_s, attributes: { via: "api" }
      )
    end

    it "answers with the enqueued job's id" do
      post "/proving/async/heralds", params: { house_id: house.id }, as: :json

      expect(response.parsed_body["job_id"]).to eq(enqueued_jobs.sole["job_id"])
    end
  end

  describe "values that travel with the job" do
    # Strings, numbers, booleans, nil, Arrays and Hashes of them come back as
    # they went in, from JSON.
    it "brings JSON values back as they went in" do
      Servus.with_context(actor: actor, count: 3, loyal: true, banners: %w[direwolf kraken], seat: { "name" => "Deepwood" }) do
        Proving::Async::Herald::Service.call_async(house: house)
      end

      contexts = herald_contexts { execute_as_a_worker_would(enqueued_jobs.sole) }

      expect(contexts.sole[:attributes])
        .to eq(count: 3, loyal: true, banners: %w[direwolf kraken], seat: { "name" => "Deepwood" })
    end

    # The :test adapter keeps the job's Hash in memory, so a Symbol comes
    # back a Symbol there.
    it "brings a Symbol back as a Symbol under the :test adapter" do
      Servus.with_context(via: :raven) { Proving::Async::Herald::Service.call_async(house: house) }

      contexts = herald_contexts { perform_enqueued_jobs }

      expect(contexts.sole[:attributes]).to eq(via: :raven)
    end

    # A queue backend writes the job as JSON. ActiveJob's own arguments keep a
    # Symbol, a Time or a record through that (it tags them), but the context
    # is written beside the arguments, as plain JSON, so the worker sees a
    # different value from the one the enqueuing code set, and from the one a
    # spec on the :test adapter sees.
    it "brings a Symbol back as a Symbol from JSON" do
      pending "gem bug: Job#serialize writes servus_context as plain JSON, so a Symbol attribute comes back a String"

      Servus.with_context(via: :raven) { Proving::Async::Herald::Service.call_async(house: house) }

      contexts = herald_contexts { execute_as_a_worker_would(enqueued_jobs.sole) }

      expect(contexts.sole[:attributes]).to eq(via: :raven)
    end

    it "brings a Time back as a Time from JSON" do
      pending "gem bug: Job#serialize writes servus_context as plain JSON, so a Time attribute comes back a String"

      sent_at = Time.zone.local(2026, 12, 10, 12)
      Servus.with_context(sent_at: sent_at) { Proving::Async::Herald::Service.call_async(house: house) }

      contexts = herald_contexts { execute_as_a_worker_would(enqueued_jobs.sole) }

      expect(contexts.sole[:attributes][:sent_at]).to eq(sent_at)
    end
  end

  describe "threads" do
    # The context is per thread. A thread started inside with_context does not
    # see it, and has to be given it.
    it "is not seen by a thread started inside with_context" do
      seen = Servus.with_context(actor: actor) { Thread.new { Servus.context.actor }.value }

      expect(seen).to be_nil
    end

    it "is seen by a thread that sets it itself" do
      seen = Servus.with_context(actor: actor) do
        outer = Servus.context
        Thread.new { Servus.with_context(actor: outer.actor, correlation_id: outer.correlation_id) { Servus.context.actor } }.value
      end

      expect(seen).to eq(actor)
    end

    it "keeps two threads' contexts apart while both run" do
      ready = Queue.new
      go = Queue.new
      threads = %w[north south].map do |realm|
        Thread.new do
          Servus.with_context(realm: realm) do
            ready << true
            go.pop
            Servus.context.attributes[:realm]
          end
        end
      end
      2.times { ready.pop }
      2.times { go << true }

      expect(threads.map(&:value)).to eq(%w[north south])
    end
  end

  describe "Servus.with_context itself" do
    it "puts the context back when the block raises" do
      expect { Servus.with_context(actor: actor) { raise ArgumentError } }.to raise_error(ArgumentError)

      expect(Servus.context).to have_attributes(actor: nil, correlation_id: nil, attributes: {})
    end

    it "returns what the block returns" do
      expect(Servus.with_context(actor: actor) { :done }).to eq(:done)
    end
  end
end
