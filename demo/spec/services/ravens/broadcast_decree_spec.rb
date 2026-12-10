# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Ravens::BroadcastDecree — fan-out, conditions and inheritance
# =============================================================================
#
# Features exercised:
#   - .call_async from inside a service, with each scheduling option
#   - emits ..., if: and unless: as a Symbol; unless: as a lambda
#   - emits ..., on: :failure with the default payload
#   - Event metadata: the emitting service, subject, actor and correlation id
#   - A result schema and async settings inherited from a base service
#
# The service enqueues; it sends nothing itself. So most examples here assert
# on the jobs it leaves in the queue.
RSpec.describe Ravens::BroadcastDecree::Service do
  let(:issuer) { create(:house, name: "Baratheon") }
  let!(:tully) { create(:house, name: "Tully") }
  let!(:arryn) { create(:house, name: "Arryn") }

  def broadcast(**options)
    described_class.call(house_id: issuer.id, message: "The king is dead", **options)
  end

  describe "the result" do
    it "counts the ravens and lists who they went to" do
      result = broadcast

      expect(result).to be_service_success
      expect(result.data[:ravens_sent]).to eq(2)
      expect(result.data[:issued_by]).to eq(issuer.id)
      expect(result.data[:recipients].pluck(:name)).to contain_exactly("Tully", "Arryn")
    end

    it "leaves out attainted houses and the issuer" do
      create(:house, :attainted, name: "Reyne")

      expect(broadcast.data[:recipients].pluck(:name)).to contain_exactly("Tully", "Arryn")
    end

    it "fails when no house is left to hear it" do
      House.where.not(id: issuer.id).destroy_all

      expect(broadcast).to be_service_failure(:"ravens.no_recipients").with_message("No house is left to hear the decree")
    end
  end

  # ---------------------------------------------------------------------------
  # call_async, option by option
  # ---------------------------------------------------------------------------
  #
  # The scheduling options go to `set`, so they never reach
  # Ravens::DispatchMessage's arguments.
  describe "enqueueing one raven per house" do
    it "passes the service's own arguments to each job" do
      expect { broadcast }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
        .with(house_id: tully.id, message: "The king is dead")
        .and have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
        .with(house_id: arryn.id, message: "The king is dead")
    end

    # wait: and priority: given to set, for this one call.
    it "delays a routine decree with wait: and sets its priority with priority:" do
      freeze_time do
        broadcast

        expect(Ravens::DispatchMessage::ServiceJob)
          .to have_been_enqueued.with(house_id: tully.id, message: "The king is dead")
                                .at(1.minute.from_now).on_queue("ravens").at_priority(20)
      end
    end

    # queue: overrides the queue Ravens::DispatchMessage declares with `async`.
    it "sends an urgent decree at once with queue: and priority:" do
      broadcast(urgent: true)

      expect(Ravens::DispatchMessage::ServiceJob)
        .to have_been_enqueued.with(house_id: tully.id, message: "The king is dead")
                              .on_queue("urgent_ravens").at_priority(0)
    end

    it "holds a decree for a given time with wait_until:" do
      coronation = 3.days.from_now.change(usec: 0)

      broadcast(deliver_at: coronation.iso8601)

      expect(Ravens::DispatchMessage::ServiceJob)
        .to have_been_enqueued.with(house_id: tully.id, message: "The king is dead").at(coronation)
    end

    it "sends a raven to each house when the jobs run" do
      perform_enqueued_jobs { broadcast }

      expect(Raven.where(house: [tully, arryn]).pluck(:message)).to eq(["The king is dead"] * 2)
    end
  end

  # ---------------------------------------------------------------------------
  # Conditional emission
  # ---------------------------------------------------------------------------
  describe "emits ..., if: with a Symbol" do
    it "emits when the named method returns true" do
      expect { broadcast(urgent: true) }.to emit_event(:urgent_decree_event)
    end

    it "does not emit when it returns false" do
      expect { broadcast }.not_to emit_event(:urgent_decree_event)
    end
  end

  describe "emits ..., unless: with a Symbol" do
    it "emits when the named method returns false" do
      expect { broadcast }.to emit_event(:decree_broadcast_event).with(hash_including(ravens_sent: 2))
    end

    it "does not emit when it returns true" do
      expect { broadcast(deliver_at: 1.day.from_now.iso8601) }.not_to emit_event(:decree_broadcast_event)
    end
  end

  describe "emits ..., unless: with a lambda" do
    it "emits when the lambda returns false" do
      House.where.not(id: issuer.id).destroy_all

      expect { broadcast }.to emit_event(:decree_unheard_event)
    end

    # The issuer does not exist. ApplicationService turns the exception into
    # a :record_not_found failure, which the lambda matches.
    it "does not emit when the lambda returns true" do
      expect { described_class.call(house_id: 999_999, message: "Hello") }
        .not_to emit_event(:decree_unheard_event)
    end
  end

  # With no `with:` and no block, a failure's payload is its error.
  describe "the default failure payload" do
    it "is the error's code, kind, message and data" do
      House.where.not(id: issuer.id).destroy_all

      expect { broadcast }
        .to emit_event(DecreeUnheardEvent)
        .with(hash_including(code: :"ravens.no_recipients", kind: :not_found,
                             message: "No house is left to hear the decree"))
    end
  end

  # ---------------------------------------------------------------------------
  # Event metadata
  # ---------------------------------------------------------------------------
  #
  # Who acted, which service emitted the event and what it is about travel as
  # metadata beside the payload. The payload stays the decree's own data.
  describe "event metadata" do
    let(:lord) { "gid://demo/House/#{issuer.id}" }

    it "names the service that emitted the event, and its subject" do
      expect { broadcast }
        .to emit_event(:decree_broadcast_event)
        .with(hash_excluding(:emitted_by))
        .with_metadata(hash_including(service: described_class.name, subject: issuer.id))
    end

    it "carries the actor and attributes set by Servus.with_context" do
      expect { Servus.with_context(actor: lord, request_id: "req-1") { broadcast } }
        .to emit_event(:decree_broadcast_event)
        .with_metadata(hash_including(actor: lord, attributes: { request_id: "req-1" }))
    end

    it "shares one correlation id between the call and the events it emits" do
      correlation_ids = []
      subscriber = ActiveSupport::Notifications.subscribe("call.servus") do |event|
        correlation_ids << event.payload[:correlation_id]
      end

      expect { broadcast(urgent: true) }
        .to emit_event(:urgent_decree_event)
        .with_metadata(hash_including(correlation_id: satisfy { |id| id == correlation_ids.first }))
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end

    it "is absent from an Event.emit payload too, which stays as built" do
      expect { RavenRequestedEvent.emit(house_id: issuer.id, message: "Hello") }
        .to emit_event(:raven_requested_event)
        .with(house_id: issuer.id, message: "Hello")
        .with_metadata(hash_including(service: nil))
    end
  end

  # ---------------------------------------------------------------------------
  # What Ravens::CourierService hands down
  # ---------------------------------------------------------------------------
  describe "inheriting from a base service" do
    it "uses the base class's result schema beside its own arguments schema" do
      expect(described_class).to have_schema(:arguments)
      expect(described_class.schema_for(:result)).to eq(Ravens::CourierService.schema_for(:result))
    end

    it "validates its result against the inherited schema" do
      tully.update_column(:standing, "exiled")

      expect { broadcast }.to raise_error(Servus::InvalidResultError, /standing/)
    end

    it "gets a job class that inherits from the base service's job" do
      expect(Ravens::BroadcastDecree::ServiceJob.superclass).to eq(Ravens::CourierServiceJob)
    end

    it "inherits the queue and priority the base declares with `async`" do
      expect { described_class.call_async(house_id: issuer.id, message: "Hello") }
        .to have_enqueued_job(Ravens::BroadcastDecree::ServiceJob).on_queue("couriers").at_priority(2)
    end
  end
end
