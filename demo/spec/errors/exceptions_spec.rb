# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# What Servus raises
# =============================================================================
#
# Features exercised:
#   - Every exception class Servus raises for a broken contract
#   - Servus::Failure, the exception form of a failure
#
# -----------------------------------------------------------------------------
# Raised, not returned
# -----------------------------------------------------------------------------
#
# A failure is an outcome: the service ran and said no, and the caller gets a
# Response. Everything in this file is a mistake in the code or in the request
# instead, and is raised.
#
# The schema exceptions share Servus::ValidationError, so one `rescue` can
# take them all. Each names the service and the place in the data.
RSpec.describe "the exceptions Servus raises" do
  let(:vault) { create(:vault) }

  describe "Servus::ValidationError" do
    it "is the parent of every schema exception" do
      expect([Servus::InvalidArgumentsError, Servus::InvalidResultError,
              Servus::InvalidStreamError, Servus::InvalidEventError])
        .to all(be < Servus::ValidationError)
    end
  end

  describe "Servus::InvalidArgumentsError" do
    # Raised before the service is built: `initialize` never sees the value.
    it "is raised for arguments that break the arguments schema" do
      expect { Ledger::RecordEntry::Service.call(vault: vault, direction: "sideways", amount: 1) }
        .to raise_error(Servus::InvalidArgumentsError, %r{Ledger::RecordEntry::Service.*`/direction`}m)
    end
  end

  describe "Servus::InvalidResultError" do
    let(:careless) do
      stub_const("IronBank::Careless", Class.new(IronBank::Terms::Service) do
        def call = success(limit: "plenty")
      end)
    end

    # The service returned, and what it returned is not what it promised.
    it "is raised for a result that breaks the result schema" do
      expect { careless.call }.to raise_error(Servus::InvalidResultError, /IronBank::Careless/)
    end

    # A failure has a contract too: the data schema of its catalog entry.
    it "is raised for failure data that breaks the catalog entry" do
      loan = stub_const("IronBank::Loans::Sloppy", Class.new(ApplicationService) do
        schema arguments: { type: "object" }

        def call = failure(:"iron_bank.loans.defaulted", data: { house: 7 })
      end)

      expect { loan.call }.to raise_error(Servus::InvalidResultError, /error iron_bank.loans.defaulted/)
    end
  end

  describe "Servus::InvalidStreamError" do
    let(:leaky) do
      stub_const("Ledger::Leaky", Class.new(Ledger::StreamEntries::Service) do
        def call = stream { |out| out << { id: "one" } }
      end)
    end

    # Raised where the value is written, which is when the stream is read.
    it "is raised for a stream value that breaks the stream schema" do
      stream = leaky.call(vault: vault).data

      expect { stream.to_a }.to raise_error(Servus::InvalidStreamError, /Ledger::Leaky/)
    end
  end

  describe "Servus::InvalidEventError" do
    # An event's payload schema is checked when the event is emitted.
    it "is raised for a payload that breaks the event's schema" do
      expect { GoldTransferredEvent.emit({ transferred: "a lot" }) }
        .to raise_error(Servus::InvalidEventError, /gold_transferred_event/)
    end
  end

  describe "Servus::SchemaRequiredError" do
    # This app requires a payload schema of every event
    # (config/initializers/servus.rb). It is not a ValidationError: no data
    # was wrong, the declaration is missing.
    it "is raised for an event with no payload schema, where one is required" do
      herald = stub_const("Ravens::Herald", Class.new(ApplicationService) do
        emits :nobody_registered_this_event, on: :success

        def call = success
      end)

      expect { herald.call }.to raise_error(Servus::SchemaRequiredError, /nobody_registered_this_event/)
      expect(Servus::SchemaRequiredError).not_to be < Servus::ValidationError
    end
  end

  describe "Servus::InitializerDefinedError" do
    # A service is built from its arguments schema. One that writes its own
    # initialize is refused the first time it is called, before it runs.
    it "is raised for a service that defines initialize" do
      handwritten = stub_const("Treasury::Handwritten", Class.new(ApplicationService) do
        schema arguments: {
          type: "object",
          properties: {
            vault: { type: "object" }
          }
        }

        def initialize(vault:)
          @vault = vault
        end

        def call = success
      end)

      expect { handwritten.call(vault: vault) }
        .to raise_error(Servus::InitializerDefinedError, /Treasury::Handwritten defines its own initialize/)
    end

    # A guard is built the same way, and refused the same way.
    it "is raised for a guard that defines initialize" do
      handwritten = stub_const("HandwrittenGuard", Class.new(Servus::Guard) do
        def initialize(vault:)
          @vault = vault
        end

        def verify = nil
      end)

      expect { handwritten.passes? }
        .to raise_error(Servus::InitializerDefinedError, /HandwrittenGuard defines its own initialize/)
    end
  end

  describe "Servus::Failure" do
    let(:response) { IronBank::Loans::Request::Service.call(house: create(:house), amount: 50_000) }
    let(:failure) { Servus::Failure.for(response) }

    # Failure.for picks the subclass named after the error's kind, so a
    # `rescue` or a `rescue_from` can be as broad or as narrow as it likes.
    it "is built from a failed response, as the subclass of its kind" do
      expect(failure).to be_a(Servus::Failure::PaymentRequired)
      expect(failure).to be_a(Servus::Failure)
    end

    it "carries the response, its error and the status of the kind" do
      expect(failure.response).to equal(response)
      expect(failure.error).to equal(response.error)
      expect(failure.status).to eq(402)
    end

    it "reads as the error does" do
      expect(failure.message).to eq(response.error.to_s)
    end

    # What the railtie gives Rails: every kind's subclass, and its status.
    it "lists the status of every kind's subclass" do
      expect(Servus::Failure.statuses)
        .to include("Servus::Failure::NotFound" => 404, "Servus::Failure::Attainted" => 451)
    end

    it "is what error! raises" do
      expect { Ravens::DispatchMessage::Service.call(house_id: 1, message: "x", destination: "beyond_the_wall") }
        .to raise_error(Servus::Failure::Unavailable)
    end
  end
end
