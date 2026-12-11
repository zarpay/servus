# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# retry_on and discard_on in a service's `async` block, run by real jobs
# =============================================================================
#
# Proving::Async::CrossNarrowSea::Service declares
#
#   async do
#     queue_as :narrow_sea
#     retry_on StormAtSea, wait: 0, attempts: 3
#     discard_on RavenShotDown
#   end
#
# Each storm writes a lost raven, so a job that is tried again knows how many
# storms it has met. perform_enqueued_jobs runs the job, and the retries it
# enqueues, until none is left.
RSpec.describe Proving::Async::CrossNarrowSea::Service do
  let(:house) { create(:house) }

  def cross(**args)
    described_class.call_async(house_id: house.id, **args)
  end

  def ravens_to(destination)
    house.ravens.where(destination: destination).count
  end

  it "configures the job class with the policies" do
    handlers = described_class.servus_job_class.rescue_handlers.map(&:first)

    expect(handlers).to include("Proving::Async::StormAtSea", "Proving::Async::RavenShotDown")
    expect(described_class.servus_job_class.queue_name).to eq("narrow_sea")
  end

  describe "a job that declines and then completes" do
    it "is tried again until the crossing completes" do
      perform_enqueued_jobs { cross(storms: 2) }

      expect([ravens_to("the_narrow_sea"), ravens_to("braavos")]).to eq([2, 1])
    end

    it "runs the service once per attempt, each in a job of its own" do
      calls = record_calls { perform_enqueued_jobs { cross(storms: 2) } }

      expect(calls.map(&:outcome)).to eq(%i[exception exception success])
    end

    it "keeps the context it was enqueued in across the retries" do
      calls = record_calls do
        Servus.with_context(actor: "gid://demo/House/9", correlation_id: "crossing-1") do
          perform_enqueued_jobs { cross(storms: 2) }
        end
      end

      expect(calls.map(&:correlation_id).uniq).to eq(["crossing-1"])
    end

    it "is enqueued again on the same queue after each storm" do
      cross(storms: 1)
      job = enqueued_jobs.sole

      expect { perform_enqueued_jobs(only: described_class.servus_job_class) { execute_as_a_worker_would(job) } }
        .to change { ravens_to("braavos") }.by(1)
    end
  end

  describe "a job that runs out of attempts" do
    # After the third storm retry_on gives up and lets the exception out of
    # the job, where the queue backend would record the decline.
    #
    # perform_enqueued_jobs's block form reports an escaping exception through
    # a Minitest-only logger helper, which RSpec examples do not have. So the
    # queue is worked off a job at a time, as a worker would, until it raises.
    def work_off_queue
      perform_enqueued_jobs until enqueued_jobs.empty?
    end

    it "raises the last storm" do
      cross(storms: 5)

      expect { work_off_queue }.to raise_error(Proving::Async::StormAtSea, "storm 3 of 5")
    end

    it "has tried exactly as many times as it was allowed" do
      cross(storms: 5)

      expect { work_off_queue }.to raise_error(Proving::Async::StormAtSea)

      expect([ravens_to("the_narrow_sea"), ravens_to("braavos")]).to eq([described_class::ATTEMPTS, 0])
    end
  end

  describe "a job that is discarded" do
    it "is dropped without raising and without trying again" do
      calls = record_calls { perform_enqueued_jobs { cross(storms: 0, archers: true) } }

      expect(calls.map(&:outcome)).to eq([:exception])
      expect(enqueued_jobs).to be_empty
    end

    it "is discarded even after a storm it was tried again for" do
      calls = record_calls { perform_enqueued_jobs { cross(storms: 1, archers: true) } }

      expect(calls.map(&:outcome)).to eq(%i[exception exception])
      expect(ravens_to("braavos")).to eq(0)
    end
  end

  describe "a job whose service declines" do
    # A decline is a response, not an exception: no retry_on applies.
    it "finishes on the first attempt with the decline" do
      calls = record_calls { perform_enqueued_jobs { cross(storms: 3, becalmed: true) } }

      expect(calls.sole.response).to be_declined(:"proving_async.crossing_refused")
      expect(ravens_to("the_narrow_sea")).to eq(0)
    end
  end

  describe "under the :inline adapter", :inline_jobs do
    # retry_on enqueues the retry with a wait (wait: 0 is still a time), which
    # the inline adapter cannot hold. The ActiveJob error comes out of
    # call_async with the storm as its cause.
    it "cannot try a job again" do
      expect { cross(storms: 1) }.to raise_error(NotImplementedError) do |error|
        expect(error.cause).to be_a(Proving::Async::StormAtSea)
      end
    end

    it "runs a job that needs no retry" do
      expect { cross(storms: 0) }.to change { ravens_to("braavos") }.by(1)
    end

    it "discards a job as it runs" do
      expect { cross(storms: 0, archers: true) }.not_to raise_error
      expect(ravens_to("braavos")).to eq(0)
    end
  end
end
