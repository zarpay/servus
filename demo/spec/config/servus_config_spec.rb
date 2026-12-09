# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Servus.config — every option
# =============================================================================
#
# Features exercised:
#   - Every option on Servus::Config, and what this app sets it to
#
# This file is the executable counterpart to config/initializers/servus.rb:
# that file explains each setting, this one proves it took effect.
RSpec.describe Servus.config do
  # Changes one setting for the length of a block, then puts it back.
  def with_config(setting, value)
    original = described_class.public_send(setting)
    described_class.public_send(:"#{setting}=", value)
    yield
  ensure
    described_class.public_send(:"#{setting}=", original)
  end

  it "is what Servus.configure yields" do
    Servus.configure { |config| expect(config).to be(described_class) }
  end

  describe "directory settings" do
    # events_dir and guards_dir are eager-required by the railtie on every boot
    # and reload — an Event or Guard outside them never registers.
    it "points the railtie at where events and guards live" do
      expect(described_class.events_dir).to eq("app/events")
      expect(described_class.guards_dir).to eq("app/guards")
    end

    # services_dir and tests_dir are only read by the generators. Services are
    # autoloaded by Rails like any other class.
    it "points the generators at where services and specs go" do
      expect(described_class.services_dir).to eq("app/services")
      expect(described_class.tests_dir).to eq("spec")
    end

    # Relative paths, the error catalog's among them, are taken from here.
    # The railtie sets it to the application root.
    it "takes relative paths from the application root" do
      expect(described_class.root).to eq(Rails.root.to_s)
    end

    # The generators read these when they run, so a change moves what they
    # write. spec/generators shows the files landing there.
    it "can be pointed elsewhere" do
      with_config(:services_dir, "app/operations") do
        expect(described_class.services_dir).to eq("app/operations")
      end

      expect(described_class.services_dir).to eq("app/services")
    end

    # Proof the eager-require worked: these classes are registered without any
    # spec having referenced them.
    it "registered every Event class at boot" do
      expect(Servus::Events::Bus.event_for(:gold_transferred_event)).to eq(GoldTransferredEvent)
      expect(Servus::Events::Bus.event_for(:raven_requested_event)).to eq(RavenRequestedEvent)
    end

    it "defined every guard's methods at boot" do
      expect(Servus::Base.instance_methods).to include(:enforce_sufficient_gold!)
      expect(Servus::Base.instance_methods).to include(:enforce_loyal_house!)
    end
  end

  describe "schema enforcement" do
    it "requires an arguments schema on every service" do
      expect(described_class.require_service_arguments_schema).to be(true)
    end

    # Deliberately off, so the harness can also show a service without one.
    # See Citadel::ConsultRecords::Service.
    it "does not require a result schema" do
      expect(described_class.require_service_result_schema).to be(false)
    end

    it "requires a payload schema on every event" do
      expect(described_class.require_event_payload_schema).to be(true)
    end

    # What the arguments flag actually buys: a service without one fails at the
    # call rather than silently validating nothing.
    it "raises for a service with no arguments schema" do
      naked = stub_const("NakedService", Class.new(Servus::Base) do
        def initialize(**) = nil
        def call = success({})
      end)

      expect { naked.call }
        .to raise_error(Servus::SchemaRequiredError, /require_service_arguments_schema/)
    end
  end

  describe "require_service_result_schema" do
    # Citadel::ConsultRecords declares no result schema. It runs as the app is
    # configured, and is refused once the flag is on.
    it "refuses a service with no result schema when turned on" do
      house = create(:house)

      with_config(:require_service_result_schema, true) do
        expect { Citadel::ConsultRecords::Service.call(house_id: house.id) }
          .to raise_error(Servus::SchemaRequiredError, /require_service_result_schema/)
      end

      expect(Citadel::ConsultRecords::Service.call(house_id: house.id)).to be_service_success
    end
  end

  describe "require_service_arguments_schema" do
    it "lets a service with no arguments schema run when turned off" do
      naked = stub_const("NakedService", Class.new(Servus::Base) do
        def initialize(**) = nil
        def call = success
      end)

      with_config(:require_service_arguments_schema, false) do
        expect(naked.call).to be_service_success
      end
    end
  end

  describe "require_event_payload_schema" do
    let(:herald) do
      stub_const("HeraldService", Class.new(ApplicationService) do
        schema arguments: { type: "object" }
        emits :nobody_registered_this_event, on: :success

        def call = success
      end)
    end

    # An event with no Event class has no schema to check its payload against.
    it "refuses an event with no Event class" do
      expect { herald.call }.to raise_error(Servus::SchemaRequiredError, /require_event_payload_schema/)
    end

    it "lets the same event through when turned off" do
      with_config(:require_event_payload_schema, false) do
        expect(herald.call).to be_service_success
      end
    end
  end

  describe "event_payload_enricher" do
    let(:from_vault) { create(:vault, gold_dragons: 100) }
    let(:to_vault) { create(:vault) }

    def transfer
      Treasury::TransferGold::Service.call(from_vault_id: from_vault.id, to_vault_id: to_vault.id, gold_dragons: 10)
    end

    before { allow(Servus::Events::Bus).to receive(:emit).and_call_original }

    # This app's enricher stamps each payload with the service that emitted it.
    it "adds to the payload of every event a service emits" do
      transfer

      expect(Servus::Events::Bus).to have_received(:emit)
        .with(:gold_transferred_event, hash_including(emitted_by: "Treasury::TransferGold::Service"))
    end

    # `Event.emit` has no service to name, and this app's enricher leaves
    # those payloads alone.
    it "is given a nil service by Event.emit" do
      payload = { house_id: create(:house).id, message: "Winter is coming" }

      RavenRequestedEvent.emit(payload)

      expect(Servus::Events::Bus).to have_received(:emit).with(:raven_requested_event, payload)
    end

    it "is told the name of the event" do
      names = []
      spy = ->(payload, event_name:, **) { names << event_name && payload }

      with_config(:event_payload_enricher, spy) { transfer }

      expect(names).to include(:gold_transferred_event)
    end

    it "leaves payloads as they were built when unset" do
      with_config(:event_payload_enricher, nil) { transfer }

      expect(Servus::Events::Bus).to have_received(:emit)
        .with(:gold_transferred_event, hash_excluding(:emitted_by))
    end
  end

  describe "logger" do
    # Nothing is assigned, so Servus writes through Rails.logger.
    # spec/logging/service_logging_spec.rb shows a logger assigned here, and
    # one assigned to a single service class.
    it "is unset, so Servus.logger is Rails.logger" do
      expect(described_class.logger).to be_nil
      expect(Servus.logger).to be(Rails.logger)
    end

    it "becomes Servus.logger when set" do
      mine = Logger.new(nil)

      with_config(:logger, mine) { expect(Servus.logger).to be(mine) }
    end
  end

  # Lockdown is always on. There is no setting for it.
  describe "lockdown" do
    it "is always on, with no setting to turn it off" do
      expect(described_class).not_to respond_to(:lockdown_enabled)
      expect(described_class).not_to respond_to(:lockdown_enabled=)
    end

    # The whole point: a caller cannot skip the lifecycle that runs validation,
    # guards, logging, and event emission.
    it "makes .new private on every service" do
      expect { Treasury::TransferGold::Service.new(from_vault_id: 1, to_vault_id: 2, gold_dragons: 3) }
        .to raise_error(NoMethodError)
    end
  end

  describe "lockdown, continued" do
    # Defining `call` in a service makes it private, so an instance obtained
    # some other way still cannot be run past the lifecycle.
    it "makes the instance's call private" do
      expect(Treasury::TransferGold::Service.private_instance_methods(false)).to include(:call)
    end

    # It covers a service that inherits from an abstract base of the app's
    # own, as well as a direct Servus::Base subclass.
    it "keeps .new private on a service with an abstract base" do
      expect { Citadel::CountRavens::Service.new(house: 1) }.to raise_error(NoMethodError, /private method/)
    end
  end

  describe "routers" do
    # Order matters: the Bus asks each in turn and deduplicates, first wins.
    it "runs the class router before the custom one" do
      expect(described_class.routers.map(&:class))
        .to eq([Servus::Events::ClassRouter, RavenRosterRouter, DecreeDigestRouter])
    end
  end

  describe "log filtering" do
    # Reuses Rails' own request-log filter list rather than maintaining a
    # second one. Note this covers service ARGUMENTS only — event payloads are
    # not filtered.
    #
    # Asserting on the CONTENT rather than on equality with
    # `Rails.application.config.filter_parameters` is deliberate: Rails
    # precompiles that array into a single regexp at some point after
    # initializers run, so the value Servus captured at boot and the value
    # Rails holds later are equivalent but not `==`.
    it "captured the Rails filter list at boot" do
      expect(described_class.log_filter_parameters).to include(:passw, :token, :secret)
    end

    # Assigning the list rebuilds the filter, so a change takes effect at once.
    it "rebuilds the filter when the list changes" do
      with_config(:log_filter_parameters, [ :sigil ]) do
        expect(described_class.parameter_filter.filter({ sigil: "direwolf", passw: "hunter2" }))
          .to eq({ sigil: "[FILTERED]", passw: "hunter2" })
      end
    end

    # With nothing to filter, arguments are logged as they are.
    it "filters nothing when the list is empty" do
      io = StringIO.new

      with_config(:log_filter_parameters, []) do
        with_config(:logger, ActiveSupport::Logger.new(io)) do
          Citadel::ConsultRecords::Service.call(house_id: create(:house).id, depth: "full")
        end
      end

      expect(io.string).to match(/depth(: |=>)"full"/)
    end

    it "builds a parameter filter that masks matching keys" do
      expect(described_class.parameter_filter.filter({ passw: "hunter2" }))
        .to eq({ passw: "[FILTERED]" })
    end
  end

  describe "the error catalog" do
    # The default is one file, config/servus/errors.yml. The initializer sets
    # a glob, relative to the application root, and every match is read into
    # one catalog. spec/errors/catalog_spec.rb covers the catalog itself.
    it "is read from every file under config/servus/errors" do
      expect(Servus::Config::DEFAULT_ERRORS_PATH).to eq("config/servus/errors.yml")
      expect(described_class.errors_path).to eq("config/servus/errors/*.yml")
      expect(Servus::Errors.files).to include(Rails.root.join("config/servus/errors/treasury.yml").to_s)
    end

    # Proof it was loaded at boot: a code and a kind that exist only in this
    # app's catalog.
    it "loaded this app's codes and kinds at boot" do
      expect(Servus::Errors.catalog[:"treasury.insufficient_gold"].kind).to eq(:unprocessable)
      expect(Servus::Errors.catalog.kinds.status(:attainted)).to eq(451)
    end

    # There is no open or strict mode: every failure names a catalog code.
    # Citadel::ConsultRecords refuses the forbidden stacks with its own
    # code, citadel.stacks_forbidden.
    it "has no mode: every failure names a catalogued code" do
      house = create(:house)

      expect(described_class).not_to respond_to(:error_catalog)
      expect(Citadel::ConsultRecords::Service.call(house_id: house.id, depth: "forbidden"))
        .to be_service_failure(:"citadel.stacks_forbidden").with_message("The forbidden stacks are closed")
    end

    # A failure that names something other than a catalog code raises rather
    # than failing: an uncatalogued failure is a programming mistake, not an
    # outcome.
    it "refuses a failure that names a kind instead of a code" do
      kindly = stub_const("Citadel::Kindly::Service", Class.new(ApplicationService) do
        schema arguments: { type: "object" }

        def call = failure(:forbidden, message: "The forbidden stacks are closed")
      end)

      expect { kindly.call }.to raise_error(Servus::Errors::UnknownCodeError, /It is a kind/)
    end
  end

  describe "stream validation" do
    # The default checks the first value a stream writes against the service's
    # `stream` schema: enough to catch a wrong shape, at almost no cost.
    it "checks the first value of a stream by default" do
      expect(described_class.stream_validation).to eq(:first)
    end

    # A service can choose for itself. The ledger checks every entry.
    it "is overridden per service with stream_validation" do
      expect(Ledger::StreamEntries::Service.stream_validation_mode).to eq(:all)
    end
  end

  describe "include_default_guards" do
    # True, which is why PresenceGuard and friends exist. Worth knowing this is
    # read at REQUIRE time inside the gem, not when assigned — so setting it in
    # an initializer would have no effect, because `require "servus"` has
    # already happened by then.
    it "is on, so the built-in guards are available" do
      expect(described_class.include_default_guards).to be(true)
      expect(Servus::Base.instance_methods).to include(:enforce_presence!)
    end
  end
end
