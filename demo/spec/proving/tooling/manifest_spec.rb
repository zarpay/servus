# frozen_string_literal: true

require "rails_helper"
require "open3"

# =============================================================================
# The manifest — Servus.manifest, and the rake tasks that print it
# =============================================================================
#
# Features exercised:
#   - Servus.manifest: services, events, guards and errors, with every key of
#     every kind of entry, for this app's own classes
#   - A service's schemas, rescue_from (inherited and its own, by code and by
#     block), emits, lazily and async
#   - An event's schema, enqueues and emitted_by
#   - A guard with a schema and one without
#   - Catalog codes with and without a message, description or data
#   - Anonymous classes left out
#   - Servus::Manifest#find by class name, event name and code
#   - `rails servus:manifest` and `rails "servus:describe[...]"`, invoked in
#     this process with Rake, and run for real as bin/rails commands
RSpec.describe "Proving::Tooling manifest" do
  # The manifest describes what is loaded, so eager load as the tasks do.
  before(:context) { Rails.application.eager_load! }

  let(:manifest) { Servus.manifest }

  def service_entry(name) = manifest[:services].find { |entry| entry[:name] == name }
  def event_entry(name)   = manifest[:events].find { |entry| entry[:name] == name }
  def guard_entry(name)   = manifest[:guards].find { |entry| entry[:name] == name }
  def code_entry(code)    = manifest[:errors][:codes].find { |entry| entry[:code] == code }

  it "has services, events, guards and errors" do
    expect(manifest.keys).to eq(%i[services events guards errors])
  end

  it "is the same as Servus::Manifest.new.to_h" do
    expect(manifest).to eq(Servus::Manifest.new.to_h)
  end

  describe "a service" do
    subject(:entry) { service_entry("Proving::Tooling::InspectVault::Service") }

    it "has its name, schemas, rescue_from, emits, lazily and async" do
      expect(entry.keys).to eq(%i[name schemas rescue_from emits lazily async])
    end

    it "lists every schema it declares, as written" do
      expect(entry[:schemas].keys).to contain_exactly(:arguments, :result, :failure)
      expect(entry[:schemas][:failure]).to eq(Proving::Tooling::InspectVault::Service.schema_for(:failure))
    end

    it "lists the rescue_from it inherits from ApplicationService, then its own" do
      expect(entry[:rescue_from]).to eq([
        { exceptions: ["ActiveRecord::RecordNotFound"], code: :record_not_found, handled_by: :code },
        { exceptions: ["Timeout::Error", "ActiveRecord::LockWaitTimeout"], code: :upstream_timeout, handled_by: :code },
        { exceptions: ["ActiveRecord::RecordInvalid"], code: nil, handled_by: :block },
        { exceptions: ["Proving::Tooling::InspectVault::RavenLost"], code: nil, handled_by: :block }
      ])
    end

    it "lists its lazy resolver" do
      expect(entry[:lazily]).to eq(vault: { finds: "Vault", by: :id, optional: false })
    end

    it "names its job" do
      expect(entry[:async]).to include(job: "Proving::Tooling::InspectVault::ServiceJob", priority: nil)
    end

    # Nothing sets a queue for this job, so ActiveJob puts it on "default".
    # ActiveJob 8.1 keeps that default as a lambda, which the manifest reads
    # as "a queue chosen at enqueue time" and shows as nil.
    it "shows the queue its job runs on" do
      pending "gem bug: the manifest shows queue nil for a job on ActiveJob's default queue"

      expect(entry[:async][:queue]).to eq("default")
    end

    it "shows a queue the service names in its async block" do
      expect(service_entry("Ravens::DispatchMessage::Service")[:async]).to include(queue: "ravens")
    end

    it "lists what a service emits" do
      expect(service_entry("Proving::Tooling::Herald::Service")[:emits])
        .to eq([{ event: :proclamation_read_event, on: :success, conditional: false }])
      expect(entry[:emits]).to eq([])
    end

    it "lists a stream service's arguments and stream schemas" do
      expect(service_entry("Proving::Tooling::CountCoins::Service")[:schemas].keys).to contain_exactly(:arguments, :stream)
    end

    it "leaves out ApplicationService's anonymous subclasses" do
      Class.new(ApplicationService)

      expect(manifest[:services].map { |service| service[:name] }).to all(be_a(String))
    end

    it "sorts services by name" do
      names = manifest[:services].map { |service| service[:name] }

      expect(names).to eq(names.sort)
    end
  end

  describe "an event" do
    subject(:entry) { event_entry(:proclamation_read_event) }

    it "has its name, class, schema, enqueues and the services that emit it" do
      expect(entry).to eq(
        name: :proclamation_read_event,
        class: "Proving::Tooling::ProclamationReadEvent",
        schema: Proving::Tooling::ProclamationReadEvent.schema_for(:payload),
        enqueues: [],
        emitted_by: ["Proving::Tooling::Herald::Service"]
      )
    end

    it "lists each event once" do
      names = manifest[:events].map { |event| event[:name] }

      expect(names).to eq(names.uniq)
      expect(names).to eq(names.sort_by(&:to_s))
    end
  end

  describe "a guard" do
    it "has its name and arguments schema" do
      expect(guard_entry("Proving::Tooling::PurseWeightGuard")).to eq(
        name: "Proving::Tooling::PurseWeightGuard",
        schemas: { arguments: Proving::Tooling::PurseWeightGuard.schema_for(:arguments) }
      )
    end

    it "has no schemas for a guard with none" do
      expect(guard_entry("Proving::Tooling::MaestersLeaveGuard")).to eq(name: "Proving::Tooling::MaestersLeaveGuard", schemas: {})
    end

    it "lists every guard in the app, the namespaced ones included" do
      expect(manifest[:guards].map { |guard| guard[:name] }).to include(
        "SufficientGoldGuard", "Ledger::UnsealedVaultGuard", "Proving::Tooling::SealIntactGuard"
      )
    end
  end

  describe "a code" do
    it "has its kind, status, description, message and data schema" do
      expect(code_entry(:"proving.tooling.seal_broken")).to eq(
        code: :"proving.tooling.seal_broken",
        kind: :conflict,
        status: 409,
        description: "A vault was opened that should have stayed sealed.",
        message: "The seal on vault %{vault_id} is broken",
        data: Servus::Errors.catalog[:"proving.tooling.seal_broken"].data_schema
      )
    end

    it "has nils for what an entry leaves out" do
      expect(code_entry(:"proving.tooling.silent_refusal"))
        .to include(kind: :forbidden, status: 403, description: nil, message: nil, data: nil)
    end

    it "lists every kind with its status" do
      expect(manifest[:errors][:kinds]).to include(conflict: 409, unprocessable: 422, forbidden: 403, unavailable: 503)
    end

    it "lists every code in the catalog" do
      expect(manifest[:errors][:codes].size).to eq(Servus::Errors.catalog.codes.size)
    end
  end

  describe "Servus::Manifest#find" do
    let(:finder) { Servus::Manifest.new }

    it "finds a service, an event by class or name, a guard and a code" do
      expect(finder.find("Proving::Tooling::Herald::Service")[:name]).to eq("Proving::Tooling::Herald::Service")
      expect(finder.find("Proving::Tooling::ProclamationReadEvent")[:name]).to eq(:proclamation_read_event)
      expect(finder.find("proclamation_read_event")[:class]).to eq("Proving::Tooling::ProclamationReadEvent")
      expect(finder.find("Proving::Tooling::SealIntactGuard")[:schemas]).to have_key(:arguments)
      expect(finder.find("proving.tooling.raven_lost")[:status]).to eq(503)
    end

    it "is nil for a name it does not know" do
      expect(finder.find("Proving::Tooling::Nobody")).to be_nil
      expect(finder.find("proving.tooling")).to be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # The rake tasks, invoked in this process
  # ---------------------------------------------------------------------------
  describe "rake servus:manifest" do
    subject(:printed) { JSON.parse(capture_stdout { run_task("servus:manifest") }) }

    def capture_stdout
      saved = $stdout
      $stdout = StringIO.new
      yield
      $stdout.string
    ensure
      $stdout = saved
    end

    it "prints the manifest as JSON" do
      expect(printed.keys).to eq(%w[services events guards errors])
    end

    it "prints the JSON form of each entry" do
      herald = printed["services"].find { |entry| entry["name"] == "Proving::Tooling::Herald::Service" }

      expect(herald["emits"]).to eq([{ "event" => "proclamation_read_event", "on" => "success", "conditional" => false }])
      expect(printed["errors"]["codes"]).to include(include("code" => "proving.tooling.purse_too_light", "status" => 422))
    end

    it "prints what Servus.manifest returns" do
      expect(printed).to eq(Servus.manifest.as_json)
    end
  end

  describe "rake servus:describe" do
    def describe_task(name)
      saved = $stdout
      $stdout = StringIO.new
      run_task("servus:describe", name)
      YAML.safe_load($stdout.string)
    ensure
      $stdout = saved
    end

    it "prints one service as YAML" do
      entry = describe_task("Proving::Tooling::InspectVault::Service")

      expect(entry["name"]).to eq("Proving::Tooling::InspectVault::Service")
      expect(entry["lazily"]).to eq("vault" => { "finds" => "Vault", "by" => "id", "optional" => false })
    end

    it "prints an event, by its name" do
      expect(describe_task("proclamation_read_event")["emitted_by"]).to eq(["Proving::Tooling::Herald::Service"])
    end

    it "prints a guard" do
      expect(describe_task("Proving::Tooling::SealIntactGuard")["schemas"]["arguments"]["required"]).to eq(["vault"])
    end

    it "prints a code" do
      expect(describe_task("proving.tooling.purse_too_light")).to include("kind" => "unprocessable", "status" => 422)
    end

    it "aborts for a name it does not know" do
      expect { describe_task("Proving::Tooling::Nobody") }
        .to raise_error(SystemExit).and output(/Servus knows nothing named "Proving::Tooling::Nobody"/).to_stderr
    end
  end

  # ---------------------------------------------------------------------------
  # The rake tasks, run as a developer runs them
  # ---------------------------------------------------------------------------
  describe "bin/rails servus:*, run for real" do
    def rails(*args)
      env = { "RAILS_ENV" => "test", "CI" => nil }
      Open3.capture3(env, "bin/rails", *args, chdir: Rails.root.to_s)
    end

    it "prints the whole manifest" do
      out, err, status = rails("servus:manifest")

      expect(status).to be_success, err
      printed = JSON.parse(out)
      expect(printed["guards"].map { |guard| guard["name"] }).to include("Proving::Tooling::PurseWeightGuard")
      expect(printed["events"].map { |event| event["name"] }).to include("proclamation_read_event")
    end

    # A fresh process with eager loading off: the task eager loads, so every
    # guard is listed, though nothing has named one yet.
    it "describes a guard nothing has loaded yet" do
      out, err, status = rails("servus:describe[Proving::Tooling::MaestersLeaveGuard]")

      expect(status).to be_success, err
      expect(YAML.safe_load(out)).to eq("name" => "Proving::Tooling::MaestersLeaveGuard", "schemas" => {})
    end

    it "exits 1 with a message for a name it does not know" do
      out, err, status = rails("servus:describe[proving.tooling.nothing]")

      expect(status.exitstatus).to eq(1)
      expect(out).to be_empty
      expect(err).to include('Servus knows nothing named "proving.tooling.nothing"')
    end
  end
end
