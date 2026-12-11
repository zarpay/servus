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
# that file explains what the app sets, this one proves each value in effect.
# spec/proving/tooling/config_settings_spec.rb changes each setting in turn.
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
    # events_dir is eager-required by the railtie on every boot and reload —
    # an Event outside it never registers.
    it "points the railtie at where events live" do
      expect(described_class.events_dir).to eq("app/events")
    end

    # services_dir, guards_dir and tests_dir are only read by the generators.
    # Services and guards are named where they are used, so Rails autoloads
    # them like any other class.
    it "points the generators at where services, guards and specs go" do
      expect(described_class.services_dir).to eq("app/services")
      expect(described_class.guards_dir).to eq("app/guards")
      expect(described_class.tests_dir).to eq("spec")
    end

    # Relative paths, the code catalog's among them, are taken from here.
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
  end

  describe "schema enforcement" do
    # Left off, so the app can also show a service without one.
    # See Citadel::ConsultRecords::Service.
    it "does not require a result schema" do
      expect(described_class.require_service_result_schema).to be(false)
    end

    it "requires a payload schema on every event" do
      expect(described_class.require_event_payload_schema).to be(true)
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

      expect(Citadel::ConsultRecords::Service.call(house_id: house.id)).to be_completed
    end
  end

  describe "default_context" do
    # config/initializers/servus.rb sets it, so every controller action, and
    # every job enqueued outside a context, runs its services in one. spec/requests/default_context_spec.rb shows
    # it from a request.
    it "is a lambda the initializer sets" do
      expect(described_class.default_context).to be_a(Proc)
    end
  end

  describe "logging" do
    it "is on by default" do
      expect(described_class.logging).to be(true)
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

  # A caller cannot skip the lifecycle that runs validation, guards, logging
  # and event emission. Lockdown is always on.
  describe "lockdown" do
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
    it "builds a parameter filter that masks matching keys" do
      expect(described_class.parameter_filter.filter({ passw: "hunter2" }))
        .to eq({ passw: "[FILTERED]" })
    end
  end

  describe "the code catalog" do
    # The default reads every file under config/servus/codes, subfolders
    # included. The initializer sets a glob for the top of that folder,
    # relative to the application root, and every match is read into one
    # catalog. spec/codes/catalog_spec.rb covers the catalog itself.
    it "is read from every file under config/servus/codes" do
      expect(Servus::Config::DEFAULT_CODES_PATH).to eq("config/servus/codes/**/*.yml")
      expect(described_class.codes_path).to eq("config/servus/codes/*.yml")
      expect(Servus::Codes.files).to include(Rails.root.join("config/servus/codes/treasury.yml").to_s)
    end

    # Proof it was loaded at boot: a code and a kind that exist only in this
    # app's catalog.
    it "loaded this app's codes and kinds at boot" do
      expect(Servus::Codes.catalog[:"treasury.insufficient_gold"].kind).to eq(:unprocessable)
      expect(Servus::Codes.catalog.kinds.status(:attainted)).to eq(451)
    end

    # A decline that names something other than a catalog code raises rather
    # than declining: an uncatalogued decline is a programming mistake, not an
    # outcome.
    it "refuses a decline that names a kind instead of a code" do
      kindly = stub_const("Citadel::Kindly::Service", Class.new(ApplicationService) do
        schema arguments: { type: "object" }

        def call = decline(:forbidden, message: "The forbidden stacks are closed")
      end)

      expect { kindly.call }.to raise_error(Servus::Codes::UnknownCodeError, /It is a kind/)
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
end
