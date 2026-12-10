# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Servus.config — every setting, at each value, changed and put back
# =============================================================================
#
# Features exercised:
#   - logging: true and false. Off, Servus writes none of its lines, the
#     notifications are still sent, and a service's own lines still appear
#   - log_filter_parameters: symbols (partial match), strings, regexps,
#     procs, nested hashes and arrays, and an empty list; in the log line and
#     in call.servus and enqueue.servus; event payloads left alone
#   - stream_validation: :first, :all, :off, and a service's own setting
#     over the config
#   - require_service_result_schema: true and false, for a success, a
#     failure and a stream
#   - require_event_payload_schema: true and false
#   - errors_path: one file, a glob, a recursive glob, an absolute path, and
#     a path that matches nothing; root
#   - The defaults of a fresh Servus::Config
#
# Each setting is changed with `with_servus_config` (spec/support/
# proving_tooling.rb), an `around` hook that puts it back after the example.
RSpec.describe "Proving::Tooling Servus.config settings" do
  let(:vault) { create(:vault, gold_dragons: 40) }
  let(:herald) { Proving::Tooling::Herald::Service }
  let(:inspect_vault) { Proving::Tooling::InspectVault::Service }

  describe "a fresh Servus::Config" do
    subject(:config) { Servus::Config.new }

    it "has the documented defaults" do
      expect(config).to have_attributes(
        services_dir: "app/services", events_dir: "app/events", guards_dir: "app/guards", tests_dir: "spec",
        require_service_result_schema: false, require_event_payload_schema: false,
        log_filter_parameters: [], errors_path: "config/servus/errors.yml",
        stream_validation: :first, logging: true, logger: nil, default_context: nil
      )
    end

    it "takes relative paths from the working directory until a root is set" do
      expect(config.root).to eq(Dir.pwd)
      config.root = Pathname("/srv/westeros")
      expect(config.root).to eq("/srv/westeros")
    end

    it "routes with one ClassRouter until routers are set" do
      expect(config.routers.map(&:class)).to eq([Servus::Events::ClassRouter])
    end
  end

  # ---------------------------------------------------------------------------
  # logging
  # ---------------------------------------------------------------------------
  describe "logging" do
    def everything
      inspect_vault.call(vault: vault, needed: 1)
      inspect_vault.call(vault: vault, needed: 100)
      herald.call(vault_id: vault.id, proclamation: "Hear me")
      Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id, create(:vault, :sealed).id]).data.to_a
      expect { inspect_vault.call(vault: vault, needed: "x") }.to raise_error(Servus::InvalidArgumentsError)
    end

    context "when true" do
      with_servus_config(logging: true)

      it "writes a line for every call, outcome, event and stream" do
        lines = servus_log { everything }

        expect(lines.grep(/Calling /).size).to eq(6)
        expect(lines.grep(/succeeded in/).size).to eq(4)
        expect(lines.grep(/failed in/).size).to eq(1)
        expect(lines.grep(/Event :proclamation_read_event/).size).to eq(1)
        expect(lines.grep(/stream failed after 1 values/).size).to eq(1)
        expect(lines.grep(/validation error/).size).to eq(1)
      end
    end

    context "when false" do
      with_servus_config(logging: false)

      it "writes none of Servus's lines" do
        expect(servus_log { everything }).to be_empty
      end

      it "still sends call.servus, emit.servus, stream.servus and enqueue.servus" do
        events = servus_notifications("call.servus", "emit.servus", "stream.servus", "enqueue.servus") do
          everything
          herald.call_async(vault_id: vault.id, proclamation: "Later")
        end

        expect(events.map(&:name).tally).to eq(
          "call.servus" => 6, "emit.servus" => 1, "stream.servus" => 1, "enqueue.servus" => 1
        )
      end

      it "still writes a service's own lines" do
        service = Class.new(ApplicationService) do
          def call
            logger.info("The maester counts the ravens")
            success(nil)
          end
        end
        stub_const("Proving::Tooling::Chatty", service)

        expect(servus_log { Proving::Tooling::Chatty.call }).to eq(["INFO The maester counts the ravens"])
      end

      # A subscriber of the app's own, as the instrumentation guide shows,
      # can write the line instead.
      it "leaves the notifications to a subscriber of the app's own" do
        lines = []
        callback = ->(event) { lines << "#{event.payload[:service].name} #{event.payload[:outcome]} #{event.payload[:code]}".strip }

        ActiveSupport::Notifications.subscribed(callback, "call.servus") { inspect_vault.call(vault: vault, needed: 100) }

        expect(lines).to eq(["Proving::Tooling::InspectVault::Service failure proving.tooling.purse_too_light"])
      end
    end

    # Read on every notification, so turning it off mid-run works at once.
    it "takes effect at once, without a reboot" do
      lines = servus_log do
        inspect_vault.call(vault: vault)
        Servus.config.logging = false
        inspect_vault.call(vault: vault)
      ensure
        Servus.config.logging = true
      end

      expect(lines.size).to eq(2)
    end
  end

  # ---------------------------------------------------------------------------
  # log_filter_parameters
  # ---------------------------------------------------------------------------
  describe "log_filter_parameters" do
    let(:args) { { vault_id: vault.id, proclamation: "Winter", seal_password: "hodor" } }

    def logged_args
      servus_log { herald.call(**args) }.first
    end

    def notified_args
      servus_notifications("call.servus") { herald.call(**args) }.last.payload[:args]
    end

    context "with the app's list (Rails' filter_parameters)" do
      # A copy of Rails' list as it stood when config/initializers/servus.rb
      # ran: filter_parameter_logging.rb's entries. Entries Rails adds later
      # (ActionText's encrypted_rich_text.*) are not in it.
      it "is the list filter_parameter_logging.rb gave Rails" do
        expect(Servus.config.log_filter_parameters).to eq(
          %i[passw email secret token _key crypt salt certificate otp ssn cvv cvc]
        )
      end

      it "masks a partial match (:passw) in the log line" do
        expect(logged_args).to include(%(seal_password: "[FILTERED]")).or include(%(:seal_password=>"[FILTERED]"))
        expect(logged_args).not_to include("hodor")
      end

      it "masks it in call.servus, and leaves the others alone" do
        expect(notified_args).to eq(vault_id: vault.id, proclamation: "Winter", seal_password: "[FILTERED]")
      end

      it "masks it in enqueue.servus" do
        event = servus_notifications("enqueue.servus") { herald.call_async(**args) }.sole

        expect(event.payload[:args][:seal_password]).to eq("[FILTERED]")
      end

      it "passes the service the real value" do
        service = Class.new(ApplicationService) do
          schema arguments: { type: "object", properties: { seal_password: { "type" => "string" } } }
          define_method(:call) { success(seen: seal_password) }
        end
        stub_const("Proving::Tooling::Keeper", service)

        expect(Proving::Tooling::Keeper.call(seal_password: "hodor").data.seen).to eq("hodor")
      end

      it "does not mask the event's payload" do
        event = servus_notifications("emit.servus") { herald.call(**args) }.sole

        expect(event.payload[:payload]).to eq(vault_id: vault.id, proclamation: "Winter")
      end
    end

    context "with a regexp" do
      with_servus_config(log_filter_parameters: [/\Aproclamation\z/])

      it "masks only the keys it matches" do
        expect(notified_args).to eq(vault_id: vault.id, proclamation: "[FILTERED]", seal_password: "hodor")
      end
    end

    context "with a string" do
      with_servus_config(log_filter_parameters: ["vault"])

      it "masks keys that contain it" do
        expect(notified_args).to include(vault_id: "[FILTERED]")
      end
    end

    context "with a proc" do
      with_servus_config(log_filter_parameters: [->(key, value) { value.reverse! if key.to_s == "proclamation" }])

      # The keys are Symbols, as the service was called with them, not the
      # Strings of request params.
      it "lets the proc rewrite the value" do
        expect(notified_args[:proclamation]).to eq("retniW")
      end

      it "does not change the value the service got" do
        args_seen = nil
        callback = ->(event) { args_seen = event.payload[:response].data }
        ActiveSupport::Notifications.subscribed(callback, "call.servus") { herald.call(**args) }

        expect(args_seen[:proclamation]).to eq("Winter")
      end
    end

    context "with nested hashes and arrays" do
      with_servus_config(log_filter_parameters: [:token])

      it "masks keys at any depth" do
        service = Class.new(ApplicationService) do
          schema arguments: { type: "object", properties: { ravens: { "type" => "array" }, escort: { "type" => "object" } } }
          def call = success(nil)
        end
        stub_const("Proving::Tooling::Rookery", service)

        event = servus_notifications("call.servus") do
          Proving::Tooling::Rookery.call(ravens: [{ token: "a", to: "Winterfell" }], escort: { captain: { token: "b" } })
        end.sole

        expect(event.payload[:args]).to eq(
          ravens: [{ token: "[FILTERED]", to: "Winterfell" }], escort: { captain: { token: "[FILTERED]" } }
        )
      end
    end

    context "when empty" do
      with_servus_config(log_filter_parameters: [])

      it "masks nothing" do
        expect(notified_args).to eq(args)
        expect(logged_args).to include("hodor")
      end
    end

    it "freezes the list it is given, and builds a new filter when it changes" do
      config = Servus::Config.new
      list = [:a]
      config.log_filter_parameters = list
      first_filter = config.parameter_filter

      expect(config.log_filter_parameters).to be_frozen
      expect(list).not_to be_frozen

      config.log_filter_parameters = [:b]
      expect(config.parameter_filter).not_to equal(first_filter)
      expect(config.parameter_filter.filter(a: 1, b: 2)).to eq(a: 1, b: "[FILTERED]")
    end

    it "takes a single key as well as a list" do
      config = Servus::Config.new
      config.log_filter_parameters = :secret

      expect(config.log_filter_parameters).to eq([:secret])
    end
  end

  # ---------------------------------------------------------------------------
  # stream_validation
  # ---------------------------------------------------------------------------
  # CountCoins has no stream_validation of its own, so the config decides.
  # The second vault holds a negative count, which its stream schema refuses
  # (gold_dragons has minimum 0).
  describe "stream_validation" do
    let!(:good) { create(:vault, gold_dragons: 5) }
    let!(:bad)  { create(:vault, gold_dragons: 6).tap { |vault| vault.update_column(:gold_dragons, -1) } }

    def count_coins(*vaults)
      Proving::Tooling::CountCoins::Service.call(vault_ids: vaults.map(&:id)).data.to_a
    end

    context "when :first (the app's setting)" do
      it "is the app's setting" do
        expect(Servus.config.stream_validation).to eq(:first)
      end

      it "refuses a bad first value" do
        expect { count_coins(bad) }.to raise_error(Servus::InvalidStreamError, /Invalid stream value from Proving::Tooling::CountCoins::Service/)
      end

      it "lets a bad later value through" do
        expect(count_coins(good, bad).last).to eq(vault_id: bad.id, gold_dragons: -1)
      end
    end

    context "when :all" do
      with_servus_config(stream_validation: :all)

      it "refuses a bad later value, after writing the good ones" do
        written = []
        stream = Proving::Tooling::CountCoins::Service.call(vault_ids: [good.id, bad.id]).data

        expect { stream.each { |value| written << value } }.to raise_error(Servus::InvalidStreamError)
        expect(written).to eq([{ vault_id: good.id, gold_dragons: 5 }])
      end
    end

    context "when :off" do
      with_servus_config(stream_validation: :off)

      it "checks nothing" do
        expect(count_coins(bad)).to eq([{ vault_id: bad.id, gold_dragons: -1 }])
      end

      # Ledger::StreamEntries says `stream_validation :all` for itself.
      it "gives way to a service's own setting" do
        entries = Ledger::StreamEntries::Service.call(vault: good).data
        LedgerEntry.create!(vault: good, direction: "credit", amount: 1)
        LedgerEntry.create!(vault: good, direction: "credit", amount: 2).update_column(:direction, "sideways")

        expect { entries.to_a }.to raise_error(Servus::InvalidStreamError)
      end
    end

    # The guide lists :first, :all and :off. Anything else is read as :off,
    # silently: a typo, or a String from an environment variable, turns the
    # check off without a word.
    context "when given a value it does not know" do
      it "refuses it when it is set" do
        pending "gem bug: config.stream_validation accepts any value, and an unknown one (\"all\", :everything) turns the check off"

        expect { Servus.config.stream_validation = "all" }.to raise_error(ArgumentError)
      ensure
        Servus.config.stream_validation = :first
      end

      it "refuses it on a service" do
        pending "gem bug: stream_validation on a service accepts any value, and an unknown one turns the check off"

        expect { Class.new(ApplicationService) { stream_validation :everything } }.to raise_error(ArgumentError)
      end
    end
  end

  # ---------------------------------------------------------------------------
  # require_service_result_schema
  # ---------------------------------------------------------------------------
  # Herald has no result schema; InspectVault has one.
  describe "require_service_result_schema" do
    context "when false (the app's setting)" do
      it "lets a service with no result schema succeed" do
        expect(herald.call(vault_id: vault.id, proclamation: "Hear me")).to be_service_success
      end
    end

    context "when true" do
      with_servus_config(require_service_result_schema: true)

      it "refuses the success of a service with no result schema" do
        expect { herald.call(vault_id: vault.id, proclamation: "Hear me") }
          .to raise_error(Servus::SchemaRequiredError, /Proving::Tooling::Herald::Service/)
      end

      it "logs it as an uncaught exception, not as a validation error" do
        lines = servus_log { expect { herald.call(vault_id: vault.id, proclamation: "Hear me") }.to raise_error(Servus::SchemaRequiredError) }

        expect(lines.last).to start_with("ERROR Proving::Tooling::Herald::Service uncaught exception: Servus::SchemaRequiredError - ")
      end

      it "lets a service with one succeed" do
        expect(inspect_vault.call(vault: vault)).to be_service_success
      end

      # Only a success needs the schema: a failure is checked against the
      # catalog, so Herald's failure (from InspectVault) goes through.
      it "lets the failure of a service with no result schema through" do
        expect(herald.call(vault_id: create(:vault, :sealed).id, proclamation: "Hear me"))
          .to be_service_failure(:"proving.tooling.seal_broken")
      end

      # A stream's data is a Servus::Stream, whose values its stream schema
      # checks; no result schema is asked for.
      it "lets a stream service with no result schema succeed" do
        expect(Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id])).to be_service_success
      end

      it "is read at call time, so it can be turned back off" do
        Servus.config.require_service_result_schema = false

        expect(herald.call(vault_id: vault.id, proclamation: "Hear me")).to be_service_success
      end
    end
  end

  # ---------------------------------------------------------------------------
  # require_event_payload_schema
  # ---------------------------------------------------------------------------
  describe "require_event_payload_schema" do
    let(:service) do
      Class.new(ApplicationService) do
        emits :proving_tooling_unwritten_event, on: :success
        def call = success(word: "unwritten")
      end
    end

    before { stub_const("Proving::Tooling::Rumour", service) }

    context "when true (the app's setting)" do
      it "refuses an event with no Event class" do
        expect { Proving::Tooling::Rumour.call }.to raise_error(Servus::SchemaRequiredError, /proving_tooling_unwritten_event/)
      end
    end

    context "when false" do
      with_servus_config(require_event_payload_schema: false)

      it "emits it unchecked" do
        expect { Proving::Tooling::Rumour.call }.to emit_event(:proving_tooling_unwritten_event).with(word: "unwritten")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # errors_path and root
  # ---------------------------------------------------------------------------
  # Each example points errors_path somewhere else and reloads the catalog,
  # then puts both back.
  describe "errors_path" do
    let(:dir) { Pathname(Dir.mktmpdir("proving-tooling-catalog")) }

    around do |example|
      saved_path = Servus.config.errors_path
      saved_root = Servus.config.instance_variable_get(:@root)
      example.run
    ensure
      Servus.config.errors_path = saved_path
      Servus.config.root = saved_root
      Servus::Errors.reload!
      FileUtils.rm_rf(dir)
    end

    def write(relative, codes)
      path = dir.join(relative)
      path.dirname.mkpath
      path.write({ "errors" => codes.to_h { |code| [code, { "kind" => "conflict" }] } }.to_yaml)
      path
    end

    it "is the app's glob, read from every file in config/servus/errors" do
      expect(Servus.config.errors_path).to eq("config/servus/errors/*.yml")
      expect(Servus::Errors.files.map { |file| File.basename(file) }).to include("proving_tooling.yml", "treasury.yml")
      expect(Servus::Errors.catalog[:"proving.tooling.seal_broken"]).to be_present
    end

    it "reads one file" do
      write("north.yml", %w[wall_breached])
      Servus.config.root = dir
      Servus.config.errors_path = "north.yml"

      expect(Servus::Errors.reload!.codes).to eq([:wall_breached])
    end

    it "reads every file a glob matches into one catalog" do
      write("north.yml", %w[wall_breached])
      write("south.yml", %w[dornish_plot])
      Servus.config.root = dir
      Servus.config.errors_path = "*.yml"

      expect(Servus::Errors.reload!.codes).to contain_exactly(:wall_breached, :dornish_plot)
    end

    it "reads a recursive glob" do
      write("north/wall.yml", %w[wall_breached])
      write("north/winterfell/crypts.yml", %w[crypt_opened])
      Servus.config.root = dir
      Servus.config.errors_path = "**/*.yml"

      expect(Servus::Errors.reload!.codes).to contain_exactly(:wall_breached, :crypt_opened)
    end

    it "reads a brace glob" do
      write("north.yml", %w[wall_breached])
      write("south.yml", %w[dornish_plot])
      write("east.yml", %w[dragons_hatched])
      Servus.config.root = dir
      Servus.config.errors_path = "{north,east}.yml"

      expect(Servus::Errors.reload!.codes).to contain_exactly(:wall_breached, :dragons_hatched)
    end

    it "takes an absolute path, whatever the root" do
      path = write("north.yml", %w[wall_breached])
      Servus.config.errors_path = path.to_s

      expect(Servus::Errors.reload!.codes).to eq([:wall_breached])
      expect(Servus::Errors.files).to eq([path.to_s])
    end

    it "is taken from the app's root, which the railtie set" do
      expect(Servus.config.root).to eq(Rails.root.to_s)
    end

    # Nothing complains about a path that matches no file: the catalog is
    # empty, and every failure then raises UnknownCodeError.
    it "gives an empty catalog for a path that matches nothing" do
      Servus.config.errors_path = "config/servus/no_such_catalog.yml"

      expect(Servus::Errors.reload!.codes).to be_empty
      expect { inspect_vault.call(vault: vault, needed: 100) }.to raise_error(Servus::Errors::UnknownCodeError)
    end
  end
end
