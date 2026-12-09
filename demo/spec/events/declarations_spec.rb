# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Declaring events, reactions and routers
# =============================================================================
#
# Features exercised:
#   - Event names: declared, inferred, and what a second declaration does
#   - `enqueue` options: priority:, job_options:, wait_until:, unless:
#   - What `enqueue` and `emits` refuse: `async:`, `invoke`, an unknown trigger
#   - Event.invocations and Event.invocations_for
#   - Routers: the base class, Invocation options, and de-duplication
#   - Event.emit from a job and from a rake task
#
# spec/events/emission_spec.rb covers what a service emits, and
# spec/events/reactions_spec.rb what an emitted event enqueues. This file is
# about the declarations themselves.
RSpec.describe "event declarations" do
  let(:house) { create(:house) }

  # An Event class nobody else has registered.
  def event_named(name, &)
    Class.new(Servus::Event) do
      event_name name
      schema payload: { type: "object" }
      class_eval(&) if block_given?
    end
  end

  def unique_name
    :"spec_event_#{SecureRandom.hex(4)}"
  end

  describe "event names" do
    it "uses the name given to event_name" do
      expect(VaultAuditedEvent.event_name).to eq(:vault_audited_event)
    end

    it "infers a name from the class name, keeping the Event suffix" do
      expect(DecreeBroadcastEvent.event_name).to eq(:decree_broadcast_event)
    end

    it "registers the class with the bus under that name" do
      expect(Servus::Events::Bus.event_for(:decree_broadcast_event)).to eq(DecreeBroadcastEvent)
    end

    it "refuses a second name for one class" do
      expect { VaultAuditedEvent.event_name(:vault_checked) }
        .to raise_error(RuntimeError, /already subscribed to :vault_audited_event/)
    end

    it "refuses a second class for one name" do
      expect { event_named(:vault_audited_event) }
        .to raise_error(RuntimeError, /already registered to VaultAuditedEvent/)
    end

    it "cannot emit before it has a name" do
      expect { Class.new(Servus::Event).emit(any: "payload") }
        .to raise_error(RuntimeError, /No event configured/)
    end
  end

  # ---------------------------------------------------------------------------
  # Reactions
  # ---------------------------------------------------------------------------
  describe "enqueue options" do
    it "passes priority: to the job" do
      expect { GoldTransferredEvent.handle(transferred: 600, from_balance: 1, to_balance: 2, house_id: house.id) }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob).at_priority(10)
    end

    # UrgentDecreeEvent nests its queue and priority under job_options:.
    it "passes job_options: to the job" do
      expect { UrgentDecreeEvent.handle(ravens_sent: 2, issued_by: house.id) }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
        .with(house_id: house.id, message: "Your urgent decree left for 2 houses")
        .on_queue("urgent_ravens").at_priority(0)
    end

    # The value is read when the Event class loads, which is why the app's
    # scheduled reaction lives in DecreeDigestRouter and not on an Event.
    it "passes wait_until: to the job" do
      midnight = Time.current.end_of_day.change(usec: 0)
      event = event_named(unique_name) { enqueue Ravens::DispatchMessage::Service, wait_until: midnight }

      expect { event.handle(house_id: house.id, message: "Curfew") }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob).at(midnight)
    end
  end

  describe "enqueue ..., unless:" do
    it "enqueues when the lambda returns false" do
      expect { DecreeBroadcastEvent.handle(ravens_sent: 2, issued_by: house.id, urgent: false) }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
        .with(house_id: house.id, message: "Your decree left for 2 houses")
    end

    it "skips the reaction when the lambda returns true" do
      expect { DecreeBroadcastEvent.handle(ravens_sent: 2, issued_by: house.id, urgent: true) }
        .not_to have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
    end
  end

  describe "what a declaration refuses" do
    it "rejects async:, because a reaction is always enqueued" do
      expect { event_named(unique_name) { enqueue Ravens::DispatchMessage::Service, async: true } }
        .to raise_error(ArgumentError, /`async:` is no longer a valid option/)
    end

    it "rejects invoke, which enqueue replaced" do
      expect { event_named(unique_name) { invoke Ravens::DispatchMessage::Service } }
        .to raise_error(NoMethodError, /renamed to `enqueue`/)
    end

    it "rejects an emits trigger other than :success, :failure and :error!" do
      expect { Class.new(ApplicationService) { emits :gold_transferred_event, on: :sometimes } }
        .to raise_error(ArgumentError, /Invalid trigger: sometimes/)
    end
  end

  # ---------------------------------------------------------------------------
  # Introspection
  # ---------------------------------------------------------------------------
  describe "reading an event's reactions" do
    it "lists every declaration, with its options" do
      expect(GoldTransferredEvent.invocations.pluck(:service_class))
        .to eq([Ledger::RecordEntry::Service, Ravens::DispatchMessage::Service])
      expect(GoldTransferredEvent.invocations.last[:options]).to include(queue: :ravens, wait: 1.minute)
    end

    it "is empty for an event that declares none" do
      expect(DecreeUnheardEvent.invocations).to eq([])
    end

    # The conditions are applied and the mapper is run, but nothing is
    # enqueued. `if:` and `unless:` are not among an invocation's options.
    it "builds the invocations a payload would produce" do
      invocations = GoldTransferredEvent.invocations_for(transferred: 600, from_balance: 1, to_balance: 2,
                                                         house_id: house.id)

      expect(invocations.map(&:service)).to eq([Ledger::RecordEntry::Service, Ravens::DispatchMessage::Service])
      expect(invocations.last.params).to include(house_id: house.id)
      expect(invocations.last.options).to eq(queue: :ravens, wait: 1.minute, priority: 10)
    end

    it "leaves out a reaction whose condition is not met" do
      invocations = GoldTransferredEvent.invocations_for(transferred: 10, from_balance: 1, to_balance: 2)

      expect(invocations.map(&:service)).to eq([Ledger::RecordEntry::Service])
    end
  end

  # ---------------------------------------------------------------------------
  # Routers
  # ---------------------------------------------------------------------------
  describe "routers" do
    it "are the list the bus asks for invocations" do
      expect(Servus.config.routers.map(&:class))
        .to eq([Servus::Events::ClassRouter, RavenRosterRouter, DecreeDigestRouter])
    end

    it "must implement resolve" do
      expect { Class.new(Servus::Events::Router).new.resolve(:any_event, {}) }
        .to raise_error(NotImplementedError, /#resolve must be implemented/)
    end

    # DecreeDigestRouter builds its invocation when the event is emitted, so
    # "the end of today" is today's.
    it "can schedule a reaction with wait_until: and job_options:" do
      freeze_time do
        expect { Servus::Events::Bus.emit(:decree_broadcast_event, { ravens_sent: 2, issued_by: house.id }) }
          .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
          .with(house_id: house.id, message: "Today's decree left for 2 houses")
          .at(Time.current.end_of_day).at_priority(20)
      end
    end

    it "contribute nothing for an event they do not know" do
      expect(DecreeDigestRouter.new.resolve(:gold_transferred_event, { issued_by: house.id })).to eq([])
    end

    # Two routers that resolve the same service with the same params produce
    # one job. The options are not part of an invocation's identity.
    it "are de-duplicated when two resolve the same invocation" do
      allow(Servus.config).to receive(:routers).and_return([DecreeDigestRouter.new, DecreeDigestRouter.new])

      expect { Servus::Events::Bus.emit(:decree_broadcast_event, { ravens_sent: 2, issued_by: house.id }) }
        .to have_enqueued_job(Ravens::DispatchMessage::ServiceJob).exactly(:once)
    end

    # An invocation enqueues with call_async, which ActiveJob provides.
    it "cannot enqueue a service that has no call_async" do
      invocation = Servus::Events::Invocation.new(service: Class.new, params: {})

      expect { invocation.enqueue }
        .to raise_error(Servus::Events::Errors::AsyncBackendMissingError, /ActiveJob is not loaded/)
    end
  end

  # ---------------------------------------------------------------------------
  # Event.emit outside a service
  # ---------------------------------------------------------------------------
  describe "Event.emit from a job" do
    it "emits one event per vault" do
      vault = create(:vault, house: house, gold_dragons: 300)

      expect { AuditVaultsJob.perform_now }
        .to emit_event(VaultAuditedEvent).with(vault_id: vault.id, balance: 300)
    end
  end

  describe "Event.emit from a rake task" do
    it "emits the event, which enqueues its reaction" do
      expect { run_task("ravens:request", house.id.to_s, "Send word") }
        .to emit_event(:raven_requested_event).with(house_id: house.id, message: "Send word")
        .and have_enqueued_job(Ravens::DispatchMessage::ServiceJob)
    end

    it "enqueues the audit job" do
      expect { run_task("treasury:audit") }.to have_enqueued_job(AuditVaultsJob).on_queue("treasury")
    end
  end
end
