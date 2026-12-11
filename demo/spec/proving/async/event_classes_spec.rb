# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Event classes — names, payload schemas, `emit`, and `enqueue` reactions
# =============================================================================
#
# The Proving::Async Event classes under app/events/proving/async, as the app
# loads them: the railtie requires every app/events/**/*_event.rb at boot.
#
# Reactions are jobs. Under the :test adapter (the default here) a spec sees
# what was enqueued; `perform_enqueued_jobs` then runs them, delays and all.
RSpec.describe "Proving::Async event classes" do
  let(:house) { create(:house, name: "Mormont") }

  # BannersCalledEvent's reactions need a house that exists.
  def banners_called(swords:, banners: swords.fdiv(100).ceil, house_id: house.id)
    Proving::Async::BannersCalledEvent.emit(house_id: house_id, swords: swords, banners: banners)
  end

  describe "names" do
    it "uses the name given to event_name" do
      expect(Proving::Async::BannersCalledEvent.event_name).to eq(:proving_async_banners_called)
    end

    it "infers a name from a namespaced class without its namespace" do
      expect(Proving::Async::HostAssembledEvent.event_name).to eq(:host_assembled_event)
    end

    it "registers each class with the bus under its name" do
      expect(Servus::Events::Bus.event_for(:host_assembled_event)).to eq(Proving::Async::HostAssembledEvent)
      expect(Servus::Events::Bus.registered_events)
        .to include(Proving::Async::BannersCalledEvent, Proving::Async::RumourSpreadEvent)
    end

    it "refuses a second class with a name the app already uses" do
      expect { Class.new(Servus::Event) { event_name :proving_async_banners_called } }
        .to raise_error(RuntimeError, /already registered to Proving::Async::BannersCalledEvent/)
    end
  end

  describe "SomeEvent.emit" do
    it "enqueues every reaction whose conditions the payload meets" do
      expect { banners_called(swords: 300) }
        .to have_enqueued_job(Proving::Async::ProvisionHost::ServiceJob).exactly(:once)
        .and not_have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
    end

    it "is seen by subscribers with no service in its metadata" do
      events = record_events { banners_called(swords: 300) }

      expect(events.sole.metadata).to have_attributes(name: :proving_async_banners_called, service: nil)
    end

    it "raises InvalidEventError for a payload that breaks the schema, before any reaction" do
      expect do
        expect { banners_called(swords: -1) }.to raise_error(Servus::InvalidEventError, /swords/)
      end.not_to have_enqueued_job
    end

    it "refuses a key the schema does not allow" do
      expect { Proving::Async::BannersCalledEvent.emit(house_id: house.id, swords: 1, banners: 1, spy: "Varys") }
        .to raise_error(Servus::InvalidEventError, /spy/)
    end

    it "refuses a payload that is not a Hash" do
      expect { Proving::Async::BannersCalledEvent.emit(nil) }.to raise_error(Servus::InvalidEventError)
    end

    it "emits nothing a subscriber can see when the payload is refused" do
      events = record_events do
        expect { banners_called(swords: -1) }.to raise_error(Servus::InvalidEventError)
      end

      expect(events).to be_empty
    end

    # A payload with String keys passes the schema, which reads JSON. The
    # conditions and mappers read Symbol keys, so they get nil: here the if:
    # lambda compares nil with 500. Payloads are written with Symbol keys, as
    # services return them.
    it "hands a String-keyed payload to the conditions and mappers as it is" do
      expect { Proving::Async::BannersCalledEvent.emit("house_id" => house.id, "swords" => 300, "banners" => 3) }
        .to raise_error(NoMethodError, /undefined method [`']>='/)
    end
  end

  describe "enqueue options" do
    it "routes a reaction with queue: and priority:, which win over the service's async defaults" do
      expect(Proving::Async::ProvisionHost::ServiceJob.queue_name).to eq("quartermaster")
      expect(Proving::Async::ProvisionHost::ServiceJob.priority).to eq(8)

      expect { banners_called(swords: 300) }
        .to have_enqueued_job(Proving::Async::ProvisionHost::ServiceJob).on_queue("provisions").at_priority(3)
    end

    it "leaves the service's own queue to a reaction that names none" do
      expect { banners_called(swords: 600) }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob).on_queue("proving_ravens")
    end

    it "delays a reaction with wait:" do
      freeze_time do
        expect { banners_called(swords: 600) }
          .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
          .with(house_id: house.id, message: "6 banners are called")
          .at(5.minutes.from_now)
      end
    end

    it "schedules a reaction for a fixed time with wait_until:" do
      expect { banners_called(swords: 1_000) }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
        .with(house_id: house.id, message: "The Long Night is over. Go home.")
        .at(Proving::Async::BannersCalledEvent::LONG_NIGHT_ENDS)
    end

    it "enqueues the same service twice when two reactions give it different arguments" do
      expect { banners_called(swords: 1_000) }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob).exactly(:twice)
    end

    it "gives priority: alone to a pass-through reaction" do
      expect { Proving::Async::HostAssembledEvent.emit(house_id: house.id, message: "Ready") }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
        .on_queue("proving_ravens").at_priority(1).with(house_id: house.id, message: "Ready")
    end
  end

  describe "enqueue conditions" do
    it "leaves out a reaction whose if: is not met" do
      expect { banners_called(swords: 499) }.not_to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
    end

    it "includes it at the edge of its if:" do
      expect { banners_called(swords: 500) }.to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
    end

    it "leaves out a reaction whose unless: is met, even when its if: is too" do
      house.update!(standing: "rebellious")

      expect { banners_called(swords: 600) }.not_to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
    end

    it "uses an unless: alone" do
      expect { Proving::Async::MusterRefusedEvent.emit(house_id: house.id, swords: 1, message: "") }
        .not_to have_enqueued_job
      expect { Proving::Async::MusterRefusedEvent.emit(house_id: house.id, swords: 1, message: "Too few") }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob).on_queue("refusals")
    end

    it "lists only the invocations a payload meets, without their conditions" do
      invocations = Proving::Async::BannersCalledEvent.invocations_for(house_id: house.id, swords: 600, banners: 6)

      expect(invocations.map { |invocation| [invocation.service, invocation.options] }).to eq([
        [Proving::Async::ProvisionHost::Service, { queue: :provisions, priority: 3 }],
        [Proving::Async::SendRaven::Service, { wait: 5.minutes }]
      ])
    end
  end

  describe "an enqueue option Servus does not know" do
    # Refused when the class body runs, so a typo declines at boot, not at the
    # first emit.
    %i[job_options async queue_name delay].each do |option|
      it "refuses #{option}: when the class is declared" do
        expect do
          Class.new(Servus::Event) { enqueue Proving::Async::SendRaven::Service, option => 1 }
        end.to raise_error(ArgumentError, /unknown enqueue option :#{option}/)
      end
    end

    it "names every unknown option at once, and the ones it knows" do
      expect do
        Class.new(Servus::Event) { enqueue Proving::Async::SendRaven::Service, retries: 3, async: true }
      end.to raise_error(ArgumentError, /unknown enqueue options :retries, :async\. Known: :queue, :wait, :wait_until, :priority, :if, :unless/)
    end
  end

  describe "running the reactions" do
    # perform_enqueued_jobs runs scheduled jobs at once, whatever their delay,
    # and the jobs those jobs enqueue.
    it "feeds the host and sends the ravens" do
      perform_enqueued_jobs { banners_called(swords: 1_000) }

      expect(house.ravens.pluck(:destination, :message)).to contain_exactly(
        ["the_muster", "2000 rations for the host"],
        ["kings_landing", "10 banners are called"],
        ["kings_landing", "The Long Night is over. Go home."],
        ["kings_landing", "2000 rations are on the road"]
      )
    end

    # The mapper gave the job a House. ActiveJob wrote it as a GlobalID, and
    # the worker loaded the record again.
    it "carries a record to the job as a GlobalID" do
      banners_called(swords: 300)
      job = enqueued_jobs.find { |entry| entry["job_class"] == "Proving::Async::ProvisionHost::ServiceJob" }

      expect(job["arguments"].first["house"]).to eq("_aj_globalid" => house.to_global_id.to_s)
    end

    it "loads the record again when a worker runs the job from JSON" do
      banners_called(swords: 300)
      job = enqueued_jobs.find { |entry| entry["job_class"] == "Proving::Async::ProvisionHost::ServiceJob" }

      expect { execute_as_a_worker_would(job) }.to change { house.ravens.count }.by(1)
    end

    # The house was destroyed between the event and the job. ActiveJob cannot
    # load it and raises DeserializationError before the service runs.
    it "declines to deserialize the job when the record is gone" do
      banners_called(swords: 300)
      job = enqueued_jobs.find { |entry| entry["job_class"] == "Proving::Async::ProvisionHost::ServiceJob" }
      house.destroy!

      expect { execute_as_a_worker_would(job) }.to raise_error(ActiveJob::DeserializationError)
    end
  end

  describe "running the reactions inline", :inline_jobs do
    # The :inline adapter runs a job as it is enqueued, so the service runs
    # inside the emit. It cannot hold a job for later: a reaction with wait:
    # or wait_until: raises there.
    it "runs a reaction with no delay as the event is emitted" do
      expect { banners_called(swords: 300) }.to change { house.ravens.where(destination: "the_muster").count }.by(1)
    end

    it "cannot run a delayed reaction" do
      expect { banners_called(swords: 600) }.to raise_error(NotImplementedError, /enqueue jobs in the future/)
    end
  end
end
