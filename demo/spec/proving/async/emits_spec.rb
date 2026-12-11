# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# `emits` — what a service emits on :complete, :decline and :error!
# =============================================================================
#
# Proving::Async::CallBanners::Service declares five events across the three
# triggers, with every way of building a payload and every form of condition.
# These examples call it for real (sqlite rows, the real catalog, the real Bus
# and its notifications) and check what crossed the bus.
RSpec.describe Proving::Async::CallBanners::Service do
  let(:house) { create(:house, name: "Tully") }

  def call_banners(**args)
    described_class.call(house_id: house.id, **args)
  end

  describe "on :complete" do
    it "emits the default payload, result.data, as a Hash" do
      expect { call_banners(swords: 250) }
        .to emit_event(:proving_async_banners_called).with(house_id: house.id, swords: 250, banners: 3)
    end

    it "can be matched by the Event class as well as by its name" do
      expect { call_banners(swords: 250) }.to emit_event(Proving::Async::BannersCalledEvent)
    end

    it "builds a payload with a block that reads the service's arguments" do
      expect { call_banners(swords: 1_200) }
        .to emit_event(:host_assembled_event)
        .with(house_id: house.id, message: "A host of 1200 swords has assembled")
    end

    it "builds a payload with `with:`, a private method" do
      expect { call_banners(swords: 250, proclaimed: false) }
        .to emit_event(:proving_async_quiet_muster).with(house_id: house.id)
    end

    it "emits every event declared on :complete, in the order they were declared" do
      events = record_events { call_banners(swords: 1_200, proclaimed: false) }

      expect(events.map(&:name))
        .to eq(%i[proving_async_banners_called host_assembled_event proving_async_quiet_muster])
    end

    it "emits each event once per call" do
      events = record_events { call_banners(swords: 1_200, proclaimed: false) }

      expect(events.map(&:name).tally.values).to all(eq(1))
    end

    it "emits nothing on :decline or :error! when the call completes" do
      expect { call_banners(swords: 250) }
        .to not_emit_event(:proving_async_muster_refused)
        .and not_emit_event(:proving_async_muster_forbidden)
    end
  end

  describe "conditions" do
    # `if:` as a lambda, which receives the result.
    it "skips the event when an if: lambda is false" do
      expect { call_banners(swords: 999) }.not_to emit_event(:host_assembled_event)
    end

    it "emits the event when an if: lambda is true, at its edge" do
      expect { call_banners(swords: 1_000) }.to emit_event(:host_assembled_event)
    end

    # `unless:` as a Symbol, naming a private method.
    it "skips the event when an unless: method is true" do
      expect { call_banners(swords: 250, proclaimed: true) }.not_to emit_event(:proving_async_quiet_muster)
    end

    it "treats a missing argument as the method says, here as proclaimed" do
      expect { call_banners(swords: 250) }.not_to emit_event(:proving_async_quiet_muster)
    end

    # A condition that is not met stops the event before its payload is
    # built: the `with:` method never runs.
    it "does not build the payload of an event it skips" do
      expect_any_instance_of(described_class).not_to receive(:quiet_payload) # rubocop:disable RSpec/AnyInstance

      call_banners(swords: 250, proclaimed: true)
    end

    it "builds it when the event is emitted" do
      expect_any_instance_of(described_class).to receive(:quiet_payload).and_call_original # rubocop:disable RSpec/AnyInstance

      call_banners(swords: 250, proclaimed: false)
    end
  end

  describe "on decline" do
    it "emits with `with:` and an if: method that picks the decline" do
      expect { call_banners(swords: 3) }
        .to emit_event(:proving_async_muster_refused)
        .with(house_id: house.id, swords: 3, message: "House Tully can raise only 3 swords")
    end

    it "emits nothing for a decline the if: method does not pick" do
      events = record_events do
        expect(described_class.call(house_id: 999_999, swords: 300)).to be_declined(:record_not_found)
      end

      expect(events).to be_empty
    end

    it "emits none of the :complete events" do
      events = record_events { call_banners(swords: 3) }

      expect(events.map(&:name)).to eq([:proving_async_muster_refused])
    end

    it "enqueues the decline event's reaction" do
      expect { call_banners(swords: 3) }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob)
        .on_queue("refusals")
        .with(house_id: house.id, message: "House Tully can raise only 3 swords")
    end
  end

  describe "on error!" do
    let(:house) { create(:house, :attainted, name: "Reyne") }

    def forbidden_call
      expect { call_banners(swords: 300) }.to raise_service_error(:"proving_async.banners_forbidden")
    end

    # The event is emitted before the exception leaves the call. The inner
    # expectation catches the exception, so the outer one sees the event.
    it "emits before raising, with the block's payload" do
      expect { forbidden_call }
        .to emit_event(:proving_async_muster_forbidden)
        .with(house_id: house.id, code: "proving_async.banners_forbidden")
    end

    it "does not also emit on :decline: the call never returns a response" do
      events = record_events { forbidden_call }

      expect(events.map(&:name)).to eq([:proving_async_muster_forbidden])
    end

    # Reactions are enqueued as the event is emitted, so the raven is on its
    # way even though the caller got an exception.
    it "enqueues the reaction even though the call raises" do
      expect { forbidden_call }
        .to have_enqueued_job(Proving::Async::SendRaven::ServiceJob).on_queue("refusals")
    end

    it "names the call that raised as the event's cause" do
      calls = nil
      events = record_events { calls = record_calls { forbidden_call } }

      expect(calls.sole.outcome).to eq(:exception)
      expect(events.sole.metadata.causation_id).to eq(calls.sole.id)
    end
  end

  describe "emit_event(...).with_metadata" do
    it "matches the metadata as a hash" do
      expect { Servus.with_context(actor: "gid://demo/House/7", reason: "war") { call_banners(swords: 250) } }
        .to emit_event(:proving_async_banners_called)
        .with_metadata(hash_including(
                         name: :proving_async_banners_called,
                         actor: "gid://demo/House/7",
                         attributes: { reason: "war" },
                         service: "Proving::Async::CallBanners::Service"
                       ))
    end

    it "needs one event to match both with and with_metadata" do
      expect { call_banners(swords: 250) }
        .not_to emit_event(:proving_async_banners_called)
        .with(hash_including(swords: 250))
        .with_metadata(hash_including(actor: "gid://demo/House/7"))
    end

    it "matches the ids and the time with matchers" do
      freeze_time do
        expect { call_banners(swords: 250) }
          .to emit_event(:proving_async_banners_called)
          .with_metadata(hash_including(
                           id: match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/),
                           occurred_at: Time.now.utc,
                           correlation_id: be_present,
                           causation_id: be_present
                         ))
      end
    end

    # The attributes are a member of their own. A key set with
    # Servus.with_context is not a top-level key of the metadata.
    it "keeps attributes under attributes:, not at the top level" do
      expect { Servus.with_context(reason: "war") { call_banners(swords: 250) } }
        .not_to emit_event(:proving_async_banners_called).with_metadata(hash_including(reason: "war"))
    end

    it "says what it got when the metadata does not match" do
      matcher = emit_event(:proving_async_banners_called).with_metadata(hash_including(actor: "nobody"))

      expect(matcher.matches?(-> { call_banners(swords: 250) })).to be_falsey
      expect(matcher.failure_message)
        .to include("expected event :proving_async_banners_called to match")
        .and include("Proving::Async::CallBanners::Service")
    end
  end

  # One schema failing stops what is left of the sequence. The events before
  # it were emitted, and their reactions enqueued, before the bad payload
  # was found.
  describe "a payload that breaks its event's schema" do
    let(:careless) do
      stub_const("Proving::Async::CarelessHerald", Class.new(ApplicationService) do
        schema arguments: { type: "object", required: %w[house_id], properties: { house_id: { "type" => "integer" } } }

        emits :proving_async_quiet_muster, on: :complete, with: :good_payload
        emits :proving_async_banners_called, on: :complete, with: :bad_payload
        emits :host_assembled_event, on: :complete, with: :good_payload

        def call = complete(house_id: house_id)

        private

        def good_payload(_result) = { house_id: house_id, message: "fine" }
        def bad_payload(_result) = { house_id: house_id, swords: "many" }
      end)
    end

    it "raises InvalidEventError, a ValidationError, naming the event" do
      expect { careless.call(house_id: house.id) }
        .to raise_error(Servus::InvalidEventError, /proving_async_banners_called/)
      expect(Servus::InvalidEventError).to be < Servus::ValidationError
    end

    it "has emitted the events before it and none after" do
      events = record_events do
        expect { careless.call(house_id: house.id) }.to raise_error(Servus::InvalidEventError)
      end

      expect(events.map(&:name)).to eq([:proving_async_quiet_muster])
    end

    it "enqueues nothing for the bad event" do
      expect do
        expect { careless.call(house_id: house.id) }.to raise_error(Servus::InvalidEventError)
      end.not_to have_enqueued_job(Proving::Async::ProvisionHost::ServiceJob)
    end
  end
end
