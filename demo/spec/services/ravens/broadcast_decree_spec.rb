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
#   - config.event_payload_enricher, as the initializer sets it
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
  # The scheduling options never reach Ravens::DispatchMessage. Servus takes
  # them out of the arguments and gives them to ActiveJob.
  describe "enqueueing one raven per house" do
    it "passes the service's own arguments to each job" do
      expect { broadcast }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
        .with(house_id: tully.id, message: "The king is dead")
        .and have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
        .with(house_id: arryn.id, message: "The king is dead")
    end

    # wait: beside the arguments, priority nested under job_options:.
    it "delays a routine decree with wait: and sets its priority through job_options:" do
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
  # The payload enricher
  # ---------------------------------------------------------------------------
  #
  # config/initializers/servus.rb adds `emitted_by` to every payload a service
  # emits. The result of this service has no such key.
  describe "config.event_payload_enricher" do
    it "adds a field to the payload before it is validated" do
      expect(broadcast.data).not_to have_key(:emitted_by)

      expect { broadcast }
        .to emit_event(:decree_broadcast_event)
        .with(hash_including(emitted_by: "Ravens::BroadcastDecree::Service"))
    end

    it "is given the event's name and the service instance" do
      seen = []
      enricher = lambda do |payload, event_name:, service:|
        seen << [event_name, service.class]
        payload.merge(emitted_by: "the spec")
      end
      allow(Servus.config).to receive(:event_payload_enricher).and_return(enricher)

      broadcast(urgent: true)

      expect(seen).to include([:urgent_decree_event, described_class])
    end

    # DecreeBroadcastEvent requires `emitted_by`, so without the enricher the
    # payload is refused.
    it "can be what makes a payload valid" do
      allow(Servus.config).to receive(:event_payload_enricher).and_return(nil)

      expect { broadcast }.to raise_error(Servus::InvalidEventError, /emitted_by/)
    end

    it "leaves an Event.emit payload as built, because no service emitted it" do
      expect { RavenRequestedEvent.emit(house_id: issuer.id, message: "Hello") }
        .to emit_event(:raven_requested_event).with(house_id: issuer.id, message: "Hello")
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
