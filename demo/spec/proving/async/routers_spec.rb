# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# config.routers — which routers the Bus asks, and in what order
# =============================================================================
#
# Proving::Async::MusterRouter is not in the app's own router list. Each
# example sets Servus.config.routers for itself and puts the app's list back.
#
# MusterRouter asks for the quartermaster with the same arguments as
# BannersCalledEvent's `enqueue`, but on its own queue. The Bus keeps one job
# per service and arguments: the first router's.
RSpec.describe "config.routers" do
  let(:house) { create(:house) }
  let(:class_router) { Servus::Events::ClassRouter.new }
  let(:muster_router) { Proving::Async::MusterRouter.new }

  def banners_called
    Proving::Async::BannersCalledEvent.emit(house_id: house.id, swords: 300, banners: 3)
  end

  def provision_jobs
    enqueued_jobs.select { |job| job["job_class"] == "Proving::Async::ProvisionHost::ServiceJob" }
  end

  it "is the class router and the app's own routers, as the initializer sets them" do
    expect(Servus.config.routers.map(&:class))
      .to eq([Servus::Events::ClassRouter, RavenRosterRouter, DecreeDigestRouter])
  end

  context "with ClassRouter first" do
    around { |example| with_servus_config(routers: [class_router, muster_router]) { example.run } }

    it "keeps the Event class's reaction and drops the router's duplicate" do
      banners_called

      expect(provision_jobs.map { |job| job["queue_name"] }).to eq(["provisions"])
    end

    it "adds the router's reactions that are not duplicates" do
      travel_to Time.zone.local(2026, 12, 10, 15, 0) do
        expect { banners_called }
          .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
          .with(house_id: house.id, message: "Muster at dawn")
          .at(Time.zone.local(2026, 12, 11, 6, 0)).at_priority(2)
      end
    end
  end

  context "with the custom router first" do
    around { |example| with_servus_config(routers: [muster_router, class_router]) { example.run } }

    it "keeps the router's reaction, on the router's queue" do
      banners_called

      expect(provision_jobs.map { |job| job["queue_name"] }).to eq(["muster_provisions"])
    end

    # The custom router's queue had no priority, so the job takes the
    # service's own default, not the Event class's priority: 3.
    it "uses the scheduling of the reaction it kept, and nothing of the one it dropped" do
      banners_called

      expect(provision_jobs.sole["priority"]).to eq(8)
    end
  end

  context "with ClassRouter alone" do
    around { |example| with_servus_config(routers: [class_router]) { example.run } }

    it "enqueues only what Event classes declare" do
      expect { banners_called }.to have_enqueued_job.exactly(:once)
    end
  end

  context "with the custom router alone" do
    around { |example| with_servus_config(routers: [muster_router]) { example.run } }

    it "ignores the Event class's enqueue declarations" do
      banners_called

      expect(enqueued_jobs.map { |job| [job["job_class"], job["queue_name"]] }).to contain_exactly(
        ["Proving::Async::SendRaven::ServiceJob", "proving_ravens"],
        ["Proving::Async::ProvisionHost::ServiceJob", "muster_provisions"]
      )
    end

    it "still validates the payload against the Event class's schema" do
      expect { Proving::Async::BannersCalledEvent.emit(house_id: house.id) }.to raise_error(Servus::InvalidEventError)
    end
  end

  context "with no routers" do
    around { |example| with_servus_config(routers: []) { example.run } }

    it "emits the event and enqueues nothing" do
      expect { expect { banners_called }.not_to have_enqueued_job }.to emit_event(:proving_async_banners_called)
    end
  end

  # A router runs inside the emit. What it raises reaches the code that
  # emitted, here a service call that had already completed.
  context "with a router that raises" do
    let(:broken_router) do
      Class.new(Servus::Events::Router) do
        def resolve(_event_name, _payload) = raise(KeyError, "the rookery is on fire")
      end.new
    end

    around { |example| with_servus_config(routers: [class_router, broken_router]) { example.run } }

    it "raises out of the service that emitted" do
      expect { Proving::Async::CallBanners::Service.call(house_id: house.id, swords: 300) }
        .to raise_error(KeyError, "the rookery is on fire")
    end

    it "enqueues none of the reactions the other routers asked for" do
      expect do
        expect { banners_called }.to raise_error(KeyError)
      end.not_to have_enqueued_job
    end
  end

  describe "a router's Invocation" do
    it "refuses a scheduling option ActiveJob does not take" do
      expect do
        Servus::Events::Invocation.new(service: Proving::Async::SendRaven::Service, params: {}, options: { retry: 3 })
      end.to raise_error(ArgumentError, /unknown scheduling option :retry for Proving::Async::SendRaven::Service/)
    end

    it "refuses if: and unless:, which a router evaluates itself" do
      expect do
        Servus::Events::Invocation.new(service: Proving::Async::SendRaven::Service, params: {}, options: { if: -> { true } })
      end.to raise_error(ArgumentError, /unknown scheduling option :if/)
    end

    it "drops a nil option rather than handing it to ActiveJob" do
      invocation = Servus::Events::Invocation.new(
        service: Proving::Async::SendRaven::Service,
        params: { house_id: house.id, message: "Nil queue" },
        options: { queue: nil, wait: nil }
      )

      expect { invocation.enqueue }.to have_enqueued_job(Proving::Async::SendRaven::ServiceJob).on_queue("proving_ravens")
    end
  end
end
