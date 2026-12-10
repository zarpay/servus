# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Generated job classes — a name the app owns, a reload, a rename
# =============================================================================
#
# Servus names each service's job after the service and publishes it beside
# it. A worker finds the job by that name, so these examples are about names:
# one the app already uses, one that is defined again when code reloads, and
# one that changes.
RSpec.describe "Proving::Async generated job classes" do
  let(:house) { create(:house) }

  # ---------------------------------------------------------------------------
  # app/services/proving/async/relieve_watch.rb beside
  # app/jobs/proving/async/relieve_watch_job.rb
  # ---------------------------------------------------------------------------
  describe "a job name the app already owns" do
    it "leaves the app's job in place" do
      expect(Proving::Async::RelieveWatchJob.superclass).to eq(ApplicationJob)
      expect(Proving::Async::RelieveWatchJob).not_to be < Servus::Extensions::Async::Job
    end

    it "gives the service a job with no name, bound to it" do
      expect(Proving::Async::RelieveWatch.servus_job_class)
        .to have_attributes(name: nil, servus_service: Proving::Async::RelieveWatch)
    end

    it "still lets the service be called" do
      expect(Proving::Async::RelieveWatch.call(house_id: house.id)).to be_service_success
    end

    it "refuses call_async at the call site, naming the constant" do
      expect { Proving::Async::RelieveWatch.call_async(house_id: house.id) }
        .to raise_error(Servus::Extensions::Async::Errors::JobNameConflictError,
                        /Proving::Async::RelieveWatchJob is already defined by the application/)
    end

    it "refuses set(...).call_async too, and enqueues nothing" do
      expect do
        expect { Proving::Async::RelieveWatch.set(queue: :x).call_async(house_id: house.id) }
          .to raise_error(Servus::Extensions::Async::Errors::JobNameConflictError)
      end.not_to have_enqueued_job
    end

    # A router, or an Event class's enqueue, ends in call_async as well.
    it "refuses an event's reaction for the service as it is emitted" do
      invocation = Servus::Events::Invocation.new(service: Proving::Async::RelieveWatch, params: { house_id: house.id })

      expect { invocation.enqueue }.to raise_error(Servus::Extensions::Async::Errors::JobNameConflictError)
    end

    it "is an AsyncError, so one rescue covers the async errors" do
      expect(Servus::Extensions::Async::Errors::JobNameConflictError).to be < Servus::Extensions::Async::Errors::AsyncError
    end

    it "runs the app's own job, which calls the service" do
      create(:house)

      expect { perform_enqueued_jobs { Proving::Async::RelieveWatchJob.perform_later } }
        .to change { Raven.where(destination: "castle_black").count }.by(House.count)
    end
  end

  # ---------------------------------------------------------------------------
  # Reloading
  # ---------------------------------------------------------------------------
  #
  # In development Rails unloads app code (removes the constants) and loads it
  # again. This app's test environment does not reload, so the examples do
  # what the reloader does by hand: remove the service's namespace and
  # evaluate the same source again.
  describe "a service defined again, as a code reload does" do
    let(:source) do
      <<~RUBY
        module Proving
          module Async
            module Sentinel
              class Service < ApplicationService
                schema arguments: { type: "object", required: %w[house_id], properties: { house_id: { "type" => "integer" } } }
                async { queue_as :sentinels }
                def call = success(version: VERSION)
              end
            end
          end
        end
      RUBY
    end

    def load_sentinel(version)
      Proving::Async.send(:remove_const, :Sentinel) if Proving::Async.const_defined?(:Sentinel, false)
      Proving::Async.const_set(:Sentinel, Module.new)
      Proving::Async::Sentinel.const_set(:VERSION, version)
      eval(source, TOPLEVEL_BINDING, "sentinel.rb") # rubocop:disable Security/Eval
      Proving::Async::Sentinel::Service
    end

    after { Proving::Async.send(:remove_const, :Sentinel) if Proving::Async.const_defined?(:Sentinel, false) }

    it "publishes a new job for the new class" do
      old_service = load_sentinel(1)
      old_job = Proving::Async::Sentinel::ServiceJob
      new_service = load_sentinel(2)

      expect(Proving::Async::Sentinel::ServiceJob).not_to equal(old_job)
      expect(Proving::Async::Sentinel::ServiceJob.servus_service).to equal(new_service)
      expect(old_job.servus_service).to equal(old_service)
    end

    it "carries the async settings of the new class" do
      load_sentinel(1)
      load_sentinel(2)

      expect(Proving::Async::Sentinel::ServiceJob.queue_name).to eq("sentinels")
    end

    # A job enqueued before the reload names the job, not the class object.
    # The worker finds the job published by the reloaded code.
    it "runs a job enqueued before the reload with the reloaded service" do
      load_sentinel(1)
      Proving::Async::Sentinel::Service.call_async(house_id: house.id)
      job = enqueued_jobs.sole
      load_sentinel(2)

      calls = record_calls { execute_as_a_worker_would(job) }

      expect(calls.sole.response.data.version).to eq(2)
    end

    # Async.install! runs when ActiveJob loads and generates a job for every
    # service already defined. After a reload the old class is still a
    # descendant of Servus::Base, but no longer owns its name; install! must
    # not give the name back to it.
    it "is not undone by install!, which skips the replaced class" do
      load_sentinel(1)
      new_service = load_sentinel(2)

      Servus::Extensions::Async.install!

      expect(Proving::Async::Sentinel::ServiceJob.servus_service).to equal(new_service)
    end

    it "warns about no constant being initialized twice" do
      load_sentinel(1)

      expect { load_sentinel(2) }.not_to output(/already initialized constant/).to_stderr
    end
  end

  # ---------------------------------------------------------------------------
  # Renaming
  # ---------------------------------------------------------------------------
  describe "a service under another name" do
    after do
      Proving::Async.send(:remove_const, :Lookout) if Proving::Async.const_defined?(:Lookout, false)
      Proving::Async.send(:remove_const, :LookoutJob) if Proving::Async.const_defined?(:LookoutJob, false)
      Proving::Async.send(:remove_const, :Watchman) if Proving::Async.const_defined?(:Watchman, false)
      Proving::Async.send(:remove_const, :WatchmanJob) if Proving::Async.const_defined?(:WatchmanJob, false)
    end

    def define_service(name)
      Proving::Async.module_eval(<<~RUBY, __FILE__, __LINE__ + 1)
        class #{name} < ApplicationService
          schema arguments: { type: "object" }
          def call = success(name: "#{name}")
        end
      RUBY
      Proving::Async.const_get(name)
    end

    # A job's name is fixed when its service is first named. Another constant
    # for the same class is an alias: it shares the job.
    it "keeps the job of the name it was defined under when given a second constant" do
      lookout = define_service(:Lookout)
      Proving::Async.const_set(:Watchman, lookout)

      expect(Proving::Async::Watchman.servus_job_class.name).to eq("Proving::Async::LookoutJob")
    end

    # Renaming a service renames its job. A job a queue still holds under the
    # old name can no longer be found by a worker running the new code.
    # Drain the queue, or keep the old name, across such a deploy.
    it "leaves a job enqueued under the old name unable to run" do
      define_service(:Lookout).call_async
      job = enqueued_jobs.sole
      Proving::Async.send(:remove_const, :Lookout)
      Proving::Async.send(:remove_const, :LookoutJob)
      define_service(:Watchman)

      expect { execute_as_a_worker_would(job) }.to raise_error(NameError, /LookoutJob/)
    end
  end
end
