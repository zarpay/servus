# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# call_async — arguments, scheduling, and what reaches the worker
# =============================================================================
#
# Proving::Async::Herald::Service takes a House (a record) and
# Proving::Async::SendRaven::Service takes an argument called `queue`. Jobs are
# enqueued on the :test adapter and then run three ways: with
# perform_enqueued_jobs, from JSON as a queue backend would, and inline.
RSpec.describe "Proving::Async call_async" do
  let(:house) { create(:house, name: "Karstark") }

  # A job constant exists once its service has loaded.
  before do
    Proving::Async::Herald::Service
    Proving::Async::SendRaven::Service
  end

  describe "the job it enqueues" do
    it "returns the enqueued job, not a response" do
      job = Proving::Async::SendRaven::Service.call_async(house_id: house.id, message: "x")

      expect(job).to be_a(Proving::Async::SendRaven::ServiceJob).and have_attributes(successfully_enqueued?: true)
    end

    it "does not run the service" do
      expect { Proving::Async::SendRaven::Service.call_async(house_id: house.id, message: "x") }
        .not_to(change { Raven.count })
    end

    it "serializes only the service's arguments; the job's class names the service" do
      Proving::Async::SendRaven::Service.call_async(house_id: house.id, message: "x")

      expect(enqueued_jobs.sole).to include(
        "job_class" => "Proving::Async::SendRaven::ServiceJob",
        "arguments" => [{ "house_id" => house.id, "message" => "x", "_aj_ruby2_keywords" => %w[house_id message] }]
      )
    end
  end

  describe "a record as an argument" do
    it "is written as its GlobalID" do
      Proving::Async::Herald::Service.call_async(house: house)

      expect(enqueued_jobs.sole["arguments"].first["house"]).to eq("_aj_globalid" => house.to_global_id.to_s)
    end

    it "is loaded again when the job runs" do
      responses = record_calls { perform_enqueued_jobs { Proving::Async::Herald::Service.call_async(house: house) } }
                  .map(&:response)

      expect(responses.sole.data.house_name).to eq("Karstark")
    end

    it "is loaded again from JSON, as a queue backend runs it" do
      Proving::Async::Herald::Service.call_async(house: house)
      house.update!(name: "Karstark of Karhold")

      calls = record_calls { execute_as_a_worker_would(enqueued_jobs.sole) }

      expect(calls.sole.response.data.house_name).to eq("Karstark of Karhold")
    end

    it "cannot be loaded once the record is gone" do
      Proving::Async::Herald::Service.call_async(house: house)
      house.destroy!

      expect { execute_as_a_worker_would(enqueued_jobs.sole) }
        .to raise_error(ActiveJob::DeserializationError, /Couldn't find House/)
    end

    it "is refused at the call site when it was never saved" do
      expect { Proving::Async::Herald::Service.call_async(house: House.new(name: "Unsaved")) }
        .to raise_error(Servus::Extensions::Async::Errors::JobEnqueueError, /Unable to serialize House|without an id/)
    end
  end

  describe "arguments ActiveJob cannot serialize" do
    # A Proc is not data. ActiveJob refuses it, and call_async reports the
    # refusal as a failure to enqueue, keeping ActiveJob's error as the cause.
    it "are refused at the call site as JobEnqueueError" do
      error = nil
      begin
        Proving::Async::SendRaven::Service.call_async(house_id: house.id, message: -> { "a spell" })
      rescue Servus::Extensions::Async::Errors::JobEnqueueError => e
        error = e
      end

      expect(error.message).to start_with("Failed to enqueue async job for Proving::Async::SendRaven::Service")
      expect(error.cause).to be_a(ActiveJob::SerializationError)
    end
  end

  describe "an argument called queue" do
    it "is an argument of the service, not the job's queue" do
      expect { Proving::Async::SendRaven::Service.call_async(house_id: house.id, message: "x", queue: "rookery") }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
        .on_queue("proving_ravens").with(house_id: house.id, message: "x", queue: "rookery")
    end

    it "reaches the service when the job runs" do
      perform_enqueued_jobs do
        Proving::Async::SendRaven::Service.set(queue: :night).call_async(house_id: house.id, message: "x", queue: "rookery")
      end

      expect(house.ravens.sole.destination).to eq("rookery")
    end

    it "sits beside set(queue:), each doing its own job" do
      expect do
        Proving::Async::SendRaven::Service.set(queue: :night).call_async(house_id: house.id, message: "x", queue: "rookery")
      end.to have_enqueued_job.on_queue("night").with(house_id: house.id, message: "x", queue: "rookery")
    end
  end

  describe "Service.set" do
    it "takes queue:, wait:, wait_until: and priority:" do
      freeze_time do
        expect { Proving::Async::Herald::Service.set(queue: :town_criers, wait: 2.hours, priority: 4).call_async(house: house) }
          .to have_enqueued_job(Proving::Async::Herald::ServiceJob).on_queue("town_criers").at(2.hours.from_now).at_priority(4)
      end
    end

    it "lets wait_until: name the time" do
      dawn = Time.zone.local(2027, 1, 1, 6)

      expect { Proving::Async::Herald::Service.set(wait_until: dawn).call_async(house: house) }
        .to have_enqueued_job(Proving::Async::Herald::ServiceJob).at(dawn)
    end

    it "ignores an option given as nil" do
      expect { Proving::Async::Herald::Service.set(queue: nil, priority: nil).call_async(house: house) }
        .to have_enqueued_job(Proving::Async::Herald::ServiceJob).on_queue("heralds")
    end

    it "can be kept and used for several calls, each enqueued alike" do
      night_herald = Proving::Async::Herald::Service.set(queue: :night)
      night_herald.call_async(house: house)
      night_herald.call_async(house: create(:house))

      expect(enqueued_jobs.map { |job| job["queue_name"] }).to eq(%w[night night])
    end

    it "does not change the service's defaults for the next call" do
      Proving::Async::Herald::Service.set(queue: :night).call_async(house: house)

      expect { Proving::Async::Herald::Service.call_async(house: house) }
        .to have_enqueued_job(Proving::Async::Herald::ServiceJob).on_queue("heralds")
    end

    it "refuses an option ActiveJob does not schedule by, naming it and the ones it knows" do
      expect { Proving::Async::Herald::Service.set(queue: :x, retries: 3) }
        .to raise_error(ArgumentError,
                        /unknown scheduling option :retries for Proving::Async::Herald::Service\.set\. Known: :wait, :wait_until, :queue, :priority/)
    end

    it "refuses the service's arguments, which go to call_async" do
      expect { Proving::Async::Herald::Service.set(house: house) }.to raise_error(ArgumentError, /:house/)
    end
  end

  describe "validation" do
    # Arguments are checked when the job runs, not when it is enqueued: the
    # job is enqueued and the service refuses it on the worker.
    it "enqueues a job whose arguments break the schema" do
      expect { Proving::Async::SendRaven::Service.call_async(house_id: house.id) }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
    end

    it "raises InvalidArgumentsError when that job runs" do
      Proving::Async::SendRaven::Service.call_async(house_id: house.id)

      expect { perform_enqueued_jobs }.to raise_error(Servus::InvalidArgumentsError, /message/)
    end
  end

  describe "a job's failure" do
    # A failure is an outcome, not an exception: the job finishes and
    # ActiveJob does not try it again.
    it "finishes the job with a failure response" do
      Proving::Async::SendRaven::Service.call_async(house_id: 999_999, message: "To nobody")

      calls = record_calls { perform_enqueued_jobs }

      expect(calls.sole.response).to be_service_failure(:record_not_found)
      expect(enqueued_jobs).to be_empty
    end
  end

  describe "running inline", :inline_jobs do
    it "runs the service as the job is enqueued" do
      expect { Proving::Async::SendRaven::Service.call_async(house_id: house.id, message: "Now") }
        .to change { house.ravens.count }.by(1)
    end

    it "carries a record through its GlobalID" do
      calls = record_calls { Proving::Async::Herald::Service.call_async(house: house) }

      expect(calls.sole.response.data.house_name).to eq("Karstark")
    end

    it "lets Servus's own errors through as they are" do
      expect { Proving::Async::SendRaven::Service.call_async(house_id: house.id) }
        .to raise_error(Servus::InvalidArgumentsError)
    end

    # The inline adapter runs the service inside perform_later, so an
    # exception the service raises comes out of call_async. Servus lets its
    # own errors through so as not to blame the enqueue for them (see the
    # example above, and the comment in Async::Call#enqueue_async), but wraps
    # any other exception as JobEnqueueError: the job was enqueued and ran, and
    # the error says enqueueing failed.
    it "lets an exception the service raised through as it is" do
      pending "gem bug: under the :inline adapter call_async wraps a service's own exception as JobEnqueueError"

      raiser = stub_const("Proving::Async::Raiser", Class.new(ApplicationService) do
        schema arguments: { type: "object" }
        def call = raise(Proving::Async::StormAtSea, "a storm in the service")
      end)

      expect { raiser.call_async }.to raise_error(Proving::Async::StormAtSea, "a storm in the service")
    end
  end
end
