# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Generators run inside the app, as `bin/rails g ...`
# =============================================================================
#
# Features exercised:
#   - bin/rails g servus:service with name:type parameters
#   - bin/rails g servus:guard with typed and untyped parameters
#   - bin/rails g servus:event in a namespace
#   - bin/rails g servus:install over an app that already has an initializer
#   - config.events_dir, guards_dir and tests_dir moved: where the
#     generators write, and which events the railtie loads at boot
#   - That what they write loads in the app (zeitwerk:check), works when
#     called, is registered and listed in the manifest, and that the specs
#     they write run green once their TODOs are filled in
#
# spec/generators/servus_generators_spec.rb runs the generator classes into
# an empty directory. These run the real command in a copy of this app
# (ProvingTooling::AppCopy), so Rails, the app's config and its autoloader
# are all in play.
RSpec.describe "Proving::Tooling generators in the app" do
  def app = @app

  def generate(*args)
    out, err, status = app.run("bin/rails", "g", *args)
    raise "bin/rails g #{args.join(' ')} failed:\n#{out}\n#{err}" unless status.success?

    out
  end

  # Everything here boots the app, so it runs once for the file.
 
  before(:context) do
    @app = ProvingTooling::AppCopy.new

    @output = {
      service: generate("servus:service", "proving/tooling/scribe_letter", "vault_id:integer", "memo:string", "urgent:boolean"),
      guard: generate("servus:guard", "proving/tooling/oath_kept", "house_id:integer", "oath:string", "sworn"),
      event: generate("servus:event", "proving/tooling/oath_sworn"),
      number_guard: generate("servus:guard", "proving/tooling/fair_price", "price:number")
    }

    @zeitwerk = app.run("bin/rails", "zeitwerk:check")

    @loaded = app.runner(<<~RUBY)
      attempt = lambda do |&block|
        value = block.call
        value.is_a?(Servus::Response) ? { "completed" => value.completed?, "data" => value.data.to_h } : value
      rescue StandardError, NoMethodError => e
        e.class.name
      end
      scribe = Proving::Tooling::ScribeLetter::Service
      guard  = Proving::Tooling::OathKeptGuard
      manifest = Servus.manifest

      puts "RESULT:" + {
        service: {
          valid: attempt.() { scribe.call(vault_id: 1, memo: "Winter", urgent: false) },
          wrong_type: attempt.() { scribe.call(vault_id: "one", memo: "Winter", urgent: false) },
          missing: attempt.() { scribe.call(vault_id: 1) },
          unknown: attempt.() { scribe.call(vault_id: 1, memo: "x", urgent: true, seal: 1) },
          new: attempt.() { scribe.new },
          job: scribe.servus_job_class.name,
          parent: scribe.superclass.name
        },
        guard: {
          passes: attempt.() { guard.passes?(house_id: 1, oath: "Words", sworn: nil) },
          enforce: attempt.() { guard.enforce!(house_id: 1, oath: "Words", sworn: "anything") },
          wrong_type: attempt.() { guard.passes?(house_id: "1", oath: "Words", sworn: nil) },
          missing: attempt.() { guard.passes?(house_id: 1, oath: "Words") },
          number: attempt.() { Proving::Tooling::FairPriceGuard.passes?(price: 1.5) }
        },
        event: {
          name: Proving::Tooling::OathSwornEvent.event_name,
          registered: Servus::Events::Bus.event_for(:oath_sworn_event)&.name,
          emit: attempt.() { Proving::Tooling::OathSwornEvent.emit(house: "Stark"); "emitted" }
        },
        manifest: {
          service: manifest[:services].any? { |s| s[:name] == "Proving::Tooling::ScribeLetter::Service" },
          guard: manifest[:guards].find { |g| g[:name] == "Proving::Tooling::OathKeptGuard" }&.dig(:schemas, :arguments, "required") ||
                 manifest[:guards].find { |g| g[:name] == "Proving::Tooling::OathKeptGuard" }&.dig(:schemas, :arguments, :required),
          event: manifest[:events].any? { |e| e[:class] == "Proving::Tooling::OathSwornEvent" }
        }
      }.to_json
    RUBY

    # Run the guard spec as generated, then with its TODOs done: values for
    # its lets, a verify that declines, a catalog entry, and the example the
    # spec's comment suggests.
    guard_spec = "spec/guards/proving/tooling/oath_kept_guard_spec.rb"
    @as_generated = app.run("bundle", "exec", "rspec", guard_spec)

    app.write(guard_spec, app.read(guard_spec)
      .sub("let(:house_id) { nil }", "let(:house_id) { 1 }")
      .sub("let(:oath) { nil }", 'let(:oath) { "Winter is coming" }')
      .sub(/^end\n\z/, <<~RUBY))
          it "declines when the words are not the house's" do
            expect { described_class.enforce!(house_id: house_id, oath: "Hear me roar", sworn: sworn) }
              .to raise_service_error(:"proving.tooling.oath_kept")
          end
        end
      RUBY
    guard_file = "app/guards/proving/tooling/oath_kept_guard.rb"
    app.write(guard_file, app.read(guard_file).sub(
      "# TODO: Return when the condition holds, and call decline when it does not",
      'decline(:"proving.tooling.oath_kept", data: { house_id: house_id }) unless oath == "Winter is coming"'
    ))
    app.write("config/servus/codes/proving_tooling_generated.yml", <<~YAML)
      codes:
        proving:
          tooling:
            oath_kept:
              kind: forbidden
              message: "House %{house_id} broke its oath"
    YAML
    @completed = app.run("bundle", "exec", "rspec",
                         guard_spec, "spec/services/proving/tooling/scribe_letter/service_spec.rb",
                         "spec/events/proving/tooling/oath_sworn_event_spec.rb")

    # The directory settings: move guards, events and specs, generate into
    # them, and boot.
    initializer = "config/initializers/servus.rb"
    app.write(initializer, app.read(initializer)
      .sub('config.events_dir   = "app/events"', 'config.events_dir   = "app/heralds"')
      .sub('config.guards_dir   = "app/guards"', 'config.guards_dir   = "app/policies"')
      .sub('config.tests_dir    = "spec"', 'config.tests_dir    = "test_specs"'))
    @moved = {
      guard: generate("servus:guard", "proving/tooling/banner_raised", "house_id:integer"),
      event: generate("servus:event", "proving/tooling/banner_seen")
    }
    @moved_boot = app.runner(<<~RUBY)
      puts "RESULT:" + {
        guard: Proving::Tooling::BannerRaisedGuard.passes?(house_id: 1),
        event: Servus::Events::Bus.event_for(:banner_seen_event)&.name,
        old_event: Servus::Events::Bus.event_for(:proclamation_read_event)&.name
      }.to_json
    RUBY

    # Last, as it replaces the app's initializer: install over the app.
    @install = app.run("bin/rails", "g", "servus:install", "--force")
    @installed = app.runner(<<~RUBY)
      puts "RESULT:" + {
        codes_path: Servus.config.codes_path,
        files: Servus::Codes.files.map { |file| file.delete_prefix(Rails.root.to_s + "/") },
        codes: Servus::Codes.catalog.codes.size,
        filter: Servus.config.log_filter_parameters
      }.to_json
    RUBY

    # Then follow the initializer's first commented example.
    app.write(initializer, app.read(initializer).sub("# config.codes_path", "config.codes_path"))
    @configured = app.runner(<<~RUBY)
      puts "RESULT:" + { codes: Servus::Codes.catalog.codes.size, seal_broken: Servus::Codes.catalog[:"proving.tooling.seal_broken"]&.kind }.to_json
    RUBY
  end

  after(:context) { @app&.remove! }

  let(:output) { @output }
  let(:loaded) { @loaded }

  describe "bin/rails g" do
    it "writes each file where config says, with its spec beside the app's specs" do
      expect(output[:service]).to include("create  app/services/proving/tooling/scribe_letter/service.rb")
        .and include("create  spec/services/proving/tooling/scribe_letter/service_spec.rb")
      expect(output[:guard]).to include("create  app/guards/proving/tooling/oath_kept_guard.rb")
        .and include("create  spec/guards/proving/tooling/oath_kept_guard_spec.rb")
      expect(output[:event]).to include("create  app/events/proving/tooling/oath_sworn_event.rb")
        .and include("create  spec/events/proving/tooling/oath_sworn_event_spec.rb")
    end

    it "writes typed parameters into the guard's arguments schema, and an untyped one as {}" do
      guard = File.read(app.path("app/guards/proving/tooling/oath_kept_guard.rb"))

      expect(guard).to include("required: %w[house_id oath sworn]")
      expect(guard).to include("house_id: { type: 'integer' }", "oath: { type: 'string' }", "sworn: {}")
    end

    it "suggests a placeholder code grouped by the guard's namespace" do
      expect(app.read("spec/guards/proving/tooling/oath_kept_guard_spec.rb")).to include(':"proving.tooling.oath_kept"')
    end

    it "writes files Zeitwerk agrees with" do
      out, err, status = @zeitwerk

      expect(status).to be_success, "#{out}\n#{err}"
      expect(out).to include("All is good!")
    end
  end

  describe "the generated service" do
    it "completes with the arguments its schema lists" do
      expect(loaded["service"]["valid"]).to eq("completed" => true, "data" => {})
    end

    it "refuses a wrong type and a missing argument" do
      expect(loaded["service"]).to include("wrong_type" => "Servus::InvalidArgumentsError", "missing" => "Servus::InvalidArgumentsError")
    end

    it "refuses an argument it does not list" do
      expect(loaded["service"]["unknown"]).to eq("ArgumentError")
    end

    it "keeps new private, has a job, and inherits Servus::Base" do
      expect(loaded["service"]).to include(
        "new" => "NoMethodError", "job" => "Proving::Tooling::ScribeLetter::ServiceJob", "parent" => "Servus::Base"
      )
    end
  end

  describe "the generated guard" do
    it "passes with an empty verify, from passes? and enforce!" do
      expect(loaded["guard"]).to include("passes" => true, "enforce" => nil)
    end

    it "checks its typed parameters" do
      expect(loaded["guard"]).to include("wrong_type" => "Servus::InvalidArgumentsError", "missing" => "Servus::InvalidArgumentsError")
    end

    it "takes a JSON Schema type such as number" do
      expect(loaded["guard"]["number"]).to be(true)
    end
  end

  describe "the generated event" do
    it "is registered under the name inferred from its class" do
      expect(loaded["event"]).to include("name" => "oath_sworn_event", "registered" => "Proving::Tooling::OathSwornEvent")
    end

    it "emits, with its object payload schema" do
      expect(loaded["event"]["emit"]).to eq("emitted")
    end
  end

  it "lists all three in the manifest" do
    expect(loaded["manifest"]).to eq("service" => true, "guard" => %w[house_id oath sworn], "event" => true)
  end

  describe "the generated specs" do
    # The guard spec's lets are nil until filled in, and nil breaks a typed
    # parameter's schema, so the one example it writes fails as generated.
    it "fail as generated for a guard with typed parameters" do
      out, = @as_generated

      expect(out).to include("1 example, 1 failure")
      expect(out).to include("Servus::InvalidArgumentsError")
    end

    it "pass once their TODOs are done" do
      out, err, status = @completed

      expect(status).to be_success, "#{out}\n#{err}"
      expect(out).to include("2 examples, 0 failures")
    end
  end

  # events_dir is where the railtie loads Event classes from at boot;
  # guards_dir and tests_dir are only where the generators write.
  describe "with events_dir, guards_dir and tests_dir moved" do
    let(:moved) { @moved }
    let(:booted) { @moved_boot }

    it "writes the guard and the event under the new directories, and their specs under tests_dir" do
      expect(moved[:guard]).to include("create  app/policies/proving/tooling/banner_raised_guard.rb")
        .and include("create  test_specs/policies/proving/tooling/banner_raised_guard_spec.rb")
      expect(moved[:event]).to include("create  app/heralds/proving/tooling/banner_seen_event.rb")
        .and include("create  test_specs/heralds/proving/tooling/banner_seen_event_spec.rb")
    end

    it "autoloads a guard from any directory under app" do
      expect(booted["guard"]).to be(true)
    end

    it "registers the events under the new events_dir at boot" do
      expect(booted["event"]).to eq("Proving::Tooling::BannerSeenEvent")
    end

    # Nothing under app/events is loaded at boot now, so nothing registers
    # its Event classes until something names one.
    it "no longer registers the events left in app/events" do
      expect(booted["old_event"]).to be_nil
    end
  end

  describe "bin/rails g servus:install over the app" do
    it "writes the catalog and the initializer" do
      out, = @install

      expect(out).to include("create  config/servus/codes/codes.yml").and include("force  config/initializers/servus.rb")
    end

    # Its initializer sets nothing, so every setting is back to its default.
    # The default codes_path reads every file under config/servus/codes, so
    # the starter catalog, which is empty, joins the app's split catalog.
    it "boots, reading the starter catalog beside the app's own" do
      expect(@installed).to include("codes_path" => "config/servus/codes/**/*.yml", "filter" => [])
      expect(@installed["files"]).to include("config/servus/codes/codes.yml", "config/servus/codes/treasury.yml")
      expect(@installed["codes"]).to be > 20
    end

    # The commented codes_path is the default, so turning it on changes nothing.
    it "reads every split catalog file once its commented codes_path is turned on" do
      expect(@configured["codes"]).to be > 20
      expect(@configured["seal_broken"]).to eq("conflict")
    end
  end
end
