# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Booting as production does, and reloading as development does
# =============================================================================
#
# Features exercised:
#   - Production boot: eager_load true, every service, guard, event and job
#     loaded at boot, the catalog read and the Failure statuses registered
#   - `bin/rails zeitwerk:check`: the app's files, Proving::Tooling's
#     included, define the constants their paths name
#   - A job named by a process with eager loading off: the documented
#     "workers must eager-load" (async-execution guide)
#   - Development reloading (`Rails.application.reloader.reload!`, which is
#     what `reload!` in the console runs):
#       - each Event class registered once, as the new class, after reload
#       - an Event's `enqueue` declarations not doubled
#       - a service's job constant rebuilt for the new service class
#       - a service's changed arguments schema enforced after reload
#       - a changed catalog file read again
#       - a changed guard's verify used after reload
#   - Reloading enabled in an environment other than development
#
# Each example runs in its own process, in a copy of this app
# (ProvingTooling::AppCopy in spec/support/proving_tooling.rb), as a
# developer or a deploy would run it. The copy is made once for the file.
RSpec.describe "Proving::Tooling boot and reload" do
  # One copy for the file, and each runner's report computed once per group:
  # every runner is a process that boots the app.
  before(:context) { @app = ProvingTooling::AppCopy.new }
  after(:context) { @app&.remove! }

  def app = @app

  # Defines a reader whose block runs once for the group, the first time an
  # example reads it.
  def self.once(name, &block)
    cache = {}
    define_method(name) { cache.fetch(:value) { cache[:value] = instance_exec(&block) } }
  end

  # SECRET_KEY_BASE_DUMMY lets production boot without credentials, as
  # `rails assets:precompile` does in a Docker build.
  def production = { "RAILS_ENV" => "production", "SECRET_KEY_BASE_DUMMY" => "1" }
  def development = { "RAILS_ENV" => "development" }

  describe "a production boot" do
    once(:booted) do
      app.runner(<<~RUBY, env: production)
        loaded = ->(mod, name) { mod.const_defined?(name, false) && mod.autoload?(name).nil? }
        puts "RESULT:" + {
          eager_load: Rails.application.config.eager_load,
          reloading: Rails.application.config.enable_reloading,
          guards_loaded: %i[SealIntactGuard PurseWeightGuard MaestersLeaveGuard].map { |name| loaded.(Proving::Tooling, name) },
          services_loaded: Servus::Base.descendants.filter_map(&:name).include?("Proving::Tooling::Herald::Service"),
          job: Proving::Tooling::Herald.const_defined?(:ServiceJob, false) && Proving::Tooling::Herald::ServiceJob.servus_service.name,
          every_service_has_its_job: Servus::Base.descendants.select(&:name).reject { |s| s.name == "ApplicationService" }
            .all? { |s| s.module_parent.const_defined?("\#{s.name.demodulize}Job", false) },
          event: Servus::Events::Bus.event_for(:proclamation_read_event)&.name,
          events: Servus::Events::Bus.registered_events.size,
          catalog_files: Servus::Errors.files.map { |file| File.basename(file) }.sort,
          seal_broken: Servus::Errors.catalog[:"proving.tooling.seal_broken"]&.kind,
          conflict_status: ActionDispatch::ExceptionWrapper.rescue_responses["Servus::Failure::Conflict"],
          invalid_arguments_status: ActionDispatch::ExceptionWrapper.rescue_responses["Servus::InvalidArgumentsError"],
          controller_has_call_service: Proving::Tooling::VaultsController.private_method_defined?(:call_service) ||
            Proving::Tooling::VaultsController.method_defined?(:call_service),
          logger: Servus.logger.equal?(Rails.logger),
          manifest_guards: Servus.manifest[:guards].map { |guard| guard[:name] }.grep(/Proving::Tooling/).sort
        }.to_json
      RUBY
    end

    it "eager loads, with reloading off" do
      expect(booted).to include("eager_load" => true, "reloading" => false)
    end

    it "loads every guard at boot, though nothing has named one" do
      expect(booted["guards_loaded"]).to eq([true, true, true])
    end

    it "loads every service, and gives each its job at boot" do
      expect(booted).to include("services_loaded" => true, "every_service_has_its_job" => true,
                                "job" => "Proving::Tooling::Herald::Service")
    end

    it "registers every Event class, the namespaced one included" do
      expect(booted["event"]).to eq("Proving::Tooling::ProclamationReadEvent")
      expect(booted["events"]).to eq(Dir[Rails.root.join("app/events/**/*_event.rb")].size)
    end

    it "reads every catalog file and tells Rails each kind's status" do
      expect(booted["catalog_files"]).to include("proving_tooling.yml", "treasury.yml")
      expect(booted).to include("seal_broken" => "conflict", "conflict_status" => 409, "invalid_arguments_status" => 422)
    end

    it "gives every controller call_service, and writes through Rails.logger" do
      expect(booted).to include("controller_has_call_service" => true, "logger" => true)
    end

    it "has every guard in the manifest without the task's eager_load!" do
      expect(booted["manifest_guards"]).to eq(%w[
        Proving::Tooling::MaestersLeaveGuard Proving::Tooling::PurseWeightGuard Proving::Tooling::SealIntactGuard
      ])
    end
  end

  describe "bin/rails zeitwerk:check" do
    it "finds every file defines the constant its path names" do
      out, err, status = app.run("bin/rails", "zeitwerk:check")

      expect(status).to be_success, "#{out}\n#{err}"
      expect(out).to include("All is good!")
    end

    it "passes in production too" do
      out, err, status = app.run("bin/rails", "zeitwerk:check", env: production)

      expect(status).to be_success, "#{out}\n#{err}"
    end
  end

  # A job is serialized with its class name, and Servus defines that class
  # when the service loads. The async guide: "Workers must eager-load".
  describe "a worker that runs a job another process enqueued" do
    once(:serialized) do
      app.runner(<<~RUBY)["job"]
        job = Proving::Tooling::Herald::Service.servus_job_class.new(vault_id: 1, proclamation: "Hear me")
        puts "RESULT:" + { job: job.serialize }.to_json
      RUBY
    end

    def deserialize_in_worker(env)
      app.runner(<<~RUBY, env: env)
        result = begin
          job = ActiveJob::Base.deserialize(#{serialized.to_json.inspect}.then { |json| JSON.parse(json) })
          job.class.name
        rescue StandardError => e
          e.class.name
        end
        puts "RESULT:" + { result: result }.to_json
      RUBY
    end

    it "is named Proving::Tooling::Herald::ServiceJob" do
      expect(serialized["job_class"]).to eq("Proving::Tooling::Herald::ServiceJob")
    end

    it "finds the job class when the worker eager loads" do
      expect(deserialize_in_worker("CI" => "1")).to eq("result" => "Proving::Tooling::Herald::ServiceJob")
    end

    # Rails 8.1 wraps the NameError in ActiveJob::UnknownJobClassError.
    it "cannot find it when the worker does not, until the service is loaded" do
      expect(deserialize_in_worker("CI" => nil)).to eq("result" => "ActiveJob::UnknownJobClassError")
    end
  end

  describe "reloading in development" do
    # What a reload leaves behind, as JSON. `reload` is Ruby that reloads.
    def reload_report(reload)
      app.runner(<<~RUBY, env: development)
        before = {
          events: Servus::Events::Bus.registered_events.map(&:name).sort,
          event_class: Servus::Events::Bus.event_for(:proclamation_read_event).object_id,
          invocations: GoldTransferredEvent.invocations.size,
          herald: Proving::Tooling::Herald::Service.object_id,
          job: Proving::Tooling::Herald::ServiceJob.object_id
        }

        #{reload}

        event_class = Servus::Events::Bus.event_for(:proclamation_read_event)
        probe = Class.new(ApplicationService) do
          emits :proclamation_read_event, on: :success
          def call = success(vault_id: 1, proclamation: "Again")
        end
        Proving::Tooling.const_set(:Probe, probe)
        emitted = begin
          Proving::Tooling::Probe.call.success? && "emitted"
        rescue => e
          e.class.name
        end

        puts "RESULT:" + {
          before: before,
          events: Servus::Events::Bus.registered_events.map(&:name).sort,
          event_is_current: event_class.equal?(Proving::Tooling::ProclamationReadEvent),
          event_is_new: event_class.object_id != before[:event_class],
          invocations: GoldTransferredEvent.invocations.size,
          emitted: emitted,
          herald_is_new: Proving::Tooling::Herald::Service.object_id != before[:herald],
          job_is_new: Proving::Tooling::Herald::ServiceJob.object_id != before[:job],
          job_runs_new_service: Proving::Tooling::Herald::ServiceJob.servus_service.equal?(Proving::Tooling::Herald::Service),
          manifest_services: Servus.manifest[:services].count { |s| s[:name] == "Proving::Tooling::Herald::Service" },
          manifest_events: Servus.manifest[:events].count { |e| e[:name] == :proclamation_read_event }
        }.to_json
      RUBY
    end

    # What the development server does: a file changed, and the next
    # request's reloader unloads the code and runs to_prepare once.
    describe "when a file changes before a request" do
      once(:reloaded) do
        reload_report(<<~RUBY)
          sleep 1.1
          FileUtils.touch(Rails.root.join("app/services/proving/tooling/herald/service.rb"))
          Rails.application.reloader.wrap { }
        RUBY
      end

      it "keeps every Event class registered once, as the class the constant now names" do
        expect(reloaded["events"]).to eq(reloaded["before"]["events"])
        expect(reloaded).to include("event_is_current" => true, "event_is_new" => true)
      end

      it "does not double an Event's enqueue declarations" do
        expect(reloaded["invocations"]).to eq(reloaded["before"]["invocations"])
      end

      it "lets a service emit after reloading" do
        expect(reloaded["emitted"]).to eq("emitted")
      end

      it "rebuilds the service's job for the new service class" do
        expect(reloaded).to include("herald_is_new" => true, "job_is_new" => true, "job_runs_new_service" => true)
      end

      it "lists each service and event once in the manifest" do
        expect(reloaded).to include("manifest_services" => 1, "manifest_events" => 1)
      end
    end

    # What `reload!` in the console runs. Rails runs the to_prepare
    # callbacks twice for it. The railtie's to_prepare clears the bus each
    # time, but registers only Event classes that have no event name yet, and
    # by the second run every class has one: the bus is left empty, and every
    # service that emits raises SchemaRequiredError (or, with
    # require_event_payload_schema off, emits to no reactions).
    describe "with reload! in the console" do
      once(:reloaded) { reload_report("Rails.application.reloader.reload!") }

      it "rebuilds the service's job for the new service class" do
        expect(reloaded).to include("herald_is_new" => true, "job_is_new" => true, "job_runs_new_service" => true)
      end

      it "keeps every Event class registered" do
        pending "gem bug: after reload! (Rails.application.reloader.reload!) in development the event bus is empty"

        expect(reloaded["events"]).to eq(reloaded["before"]["events"])
      end

      it "lets a service emit after reloading" do
        pending "gem bug: after reload! in development a service that emits raises Servus::SchemaRequiredError"

        expect(reloaded["emitted"]).to eq("emitted")
      end
    end

    describe "after the code changes" do
      let(:scribe) { "app/services/proving/tooling/scribe/service.rb" }

      def scribe_source(min_length)
        <<~RUBY
          module Proving
            module Tooling
              module Scribe
                class Service < ApplicationService
                  schema arguments: { type: "object", required: %w[words], properties: { words: { "type" => "string", "minLength" => #{min_length} } } }
                  def call = success(words: words)
                end
              end
            end
          end
        RUBY
      end

      after { FileUtils.rm_f(app.path(scribe)) }

      it "enforces the new schema, the guard's new rule and the new catalog entry" do
        # 10 and then 1: the two versions differ in size. Bootsnap's compile
        # cache keys a file on its mtime (to the second) and size, so a file
        # rewritten within a second at the same size would load stale.
        app.write(scribe, scribe_source(10))

        result = app.runner(<<~RUBY, env: development)
          attempt = -> { Proving::Tooling::Scribe::Service.call(words: "ink").success? rescue $!.class.name }
          guard = -> { Proving::Tooling::PurseWeightGuard.passes?(held: 1, needed: 2) }
          before = { scribe: attempt.(), guard: guard.(), code: Servus::Errors.catalog[:"proving.tooling.ink_spilled"].nil? }

          root = Rails.root
          File.write(root.join(#{scribe.inspect}), #{scribe_source(1).inspect})
          guard_file = root.join("app/guards/proving/tooling/purse_weight_guard.rb")
          File.write(guard_file, File.read(guard_file).sub("return if held >= needed", "return if held * 2 >= needed"))
          catalog = root.join("config/servus/errors/proving_tooling.yml")
          File.write(catalog, File.read(catalog) + "\\n      ink_spilled:\\n        kind: conflict\\n")

          Rails.application.reloader.reload!

          after = { scribe: attempt.(), guard: guard.(), code: Servus::Errors.catalog[:"proving.tooling.ink_spilled"]&.kind }
          puts "RESULT:" + { before: before, after: after }.to_json
        RUBY

        expect(result["before"]).to eq("scribe" => "Servus::InvalidArgumentsError", "guard" => false, "code" => true)
        expect(result["after"]).to eq("scribe" => true, "guard" => true, "code" => "conflict")
      ensure
        FileUtils.cp(Rails.root.join("app/guards/proving/tooling/purse_weight_guard.rb"), app.path("app/guards/proving/tooling/purse_weight_guard.rb"))
        FileUtils.cp(Rails.root.join("config/servus/errors/proving_tooling.yml"), app.path("config/servus/errors/proving_tooling.yml"))
      end
    end
  end

  # The railtie forgets registered events before each reload only when
  # Rails.env is development. An app that turns reloading on in another
  # environment (a "staging" that reloads, or a test env with reloading on)
  # registers each Event class a second time on reload, which raises.
  describe "reloading in an environment other than development" do
    let(:staging) { "config/environments/staging.rb" }

    before do
      app.write(staging, app.read("config/environments/development.rb"))
      app.write("config/database.yml", "#{app.read('config/database.yml')}\nstaging:\n  <<: *default\n  database: storage/staging.sqlite3\n")
    end

    after do
      FileUtils.rm_f(app.path(staging))
      FileUtils.cp(Rails.root.join("config/database.yml"), app.path("config/database.yml"))
    end

    it "keeps every Event class registered once" do
      pending "gem bug: the railtie clears the event bus on reload only when Rails.env.development?, so reloading elsewhere raises \"Event ... is already registered\""

      result = app.runner(<<~RUBY, env: { "RAILS_ENV" => "staging" })
        outcome = begin
          Rails.application.reloader.reload!
          "reloaded"
        rescue => e
          e.message
        end
        puts "RESULT:" + { outcome: outcome, reloading: Rails.application.config.enable_reloading }.to_json
      RUBY

      expect(result).to eq("outcome" => "reloaded", "reloading" => true)
    end
  end
end
