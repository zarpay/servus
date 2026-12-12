# frozen_string_literal: true

require "rails_helper"
require "rails/generators"
require "generators/servus/install/install_generator"
require "generators/servus/service/service_generator"
require "generators/servus/event/event_generator"
require "generators/servus/guard/guard_generator"

# =============================================================================
# Generators — run for real, into a throwaway directory
# =============================================================================
#
# Features exercised:
#   - servus:install, and that what it writes loads
#   - servus:service with name:type parameters
#   - servus:event and servus:guard with a namespace, and with a name that
#     already carries its suffix
#   - --no-docs
#   - Paths following config.services_dir, events_dir, guards_dir and tests_dir
#   - Destroying what a generator wrote
#
# -----------------------------------------------------------------------------
# Why run them rather than read them
# -----------------------------------------------------------------------------
#
# A generator's output is code somebody will commit. The only honest test is
# to generate it and ask Ruby whether it is any good: does it parse, does the
# class it defines behave. Each example below writes into a temporary
# directory with `destination_root`, so this app's own files are never
# touched.
#
# From a terminal these are:
#
#     bin/rails g servus:install
#     bin/rails g servus:service treasury/settle_ledger vault_id:integer memo
#     bin/rails g servus:event treasury/ledger_settled
#     bin/rails g servus:guard treasury/vault_unsealed
RSpec.describe "Servus generators" do
  let(:root) { Dir.mktmpdir("servus-demo-generators") }

  after { FileUtils.rm_rf(root) }

  # --quiet stops Thor printing "create ..." for each file.
  def generate(generator, *arguments)
    generator.start([*arguments, "--quiet"], destination_root: root)
  end

  def generated(path)
    File.read(File.join(root, path))
  end

  describe "servus:install" do
    before { generate(Servus::Generators::InstallGenerator) }

    it "writes the code catalog where Servus reads it by default" do
      expect(Dir.glob(File.join(root, Servus::Config::DEFAULT_CODES_PATH)))
        .to eq([File.join(root, "config/servus/codes/codes.yml")])
    end

    # The starter catalog has a commented example and no entries. It is a
    # valid catalog as written, so a freshly installed app boots.
    it "writes a catalog that loads" do
      catalog = YAML.safe_load(generated("config/servus/codes/codes.yml"))

      expect(catalog).to eq("codes" => {})
    end

    # Every setting in the initializer is commented out: it changes nothing
    # until it is edited.
    it "writes an initializer that parses and sets nothing" do
      initializer = generated("config/initializers/servus.rb")

      expect { RubyVM::InstructionSequence.compile(initializer) }.not_to raise_error
      expect(initializer.lines.grep(/^\s*config\./)).to be_empty
      expect(initializer).to include("config.codes_path", "config.log_filter_parameters")
      expect(initializer).not_to include("config.error_catalog", "config.lockdown_enabled")
    end
  end

  describe "servus:service" do
    before { generate(Servus::Generators::ServiceGenerator, "generated/settle_ledger", "vault_id:integer", "memo") }

    let(:service) { generated("app/services/generated/settle_ledger/service.rb") }

    # One module for each part of the name, not `module Generated::SettleLedger`,
    # so the file does not depend on the outer module existing already.
    it "nests the class in a module for each part of its name" do
      expect(service).to include("module Generated\n  module SettleLedger\n")
      expect(service).to include("class Service < Servus::Base")
    end

    # `name:type` is the Rails convention for generator arguments. The type is
    # a JSON Schema type and goes straight into the arguments schema.
    it "writes a parameter's type into the arguments schema" do
      expect(service).to include("vault_id: { type: 'integer' }")
      expect(service).to include("memo: {}")
    end

    # The schema is the only declaration: Servus builds the service from it.
    it "writes no initialize" do
      expect(service).not_to include("def initialize")
    end

    # The proof: load the file, and the schema it declared refuses a String
    # where it said integer.
    it "generates a service that works" do
      load File.join(root, "app/services/generated/settle_ledger/service.rb")

      expect(Generated::SettleLedger::Service.call(vault_id: 1, memo: "x")).to be_completed
      expect { Generated::SettleLedger::Service.call(vault_id: "one", memo: "x") }
        .to raise_error(Servus::InvalidArgumentsError)
    end

    it "writes the spec beside the other service specs" do
      expect(generated("spec/services/generated/settle_ledger/service_spec.rb"))
        .to include("RSpec.describe Generated::SettleLedger::Service")
    end
  end

  describe "where a service's files go" do
    around do |example|
      original = [Servus.config.services_dir, Servus.config.tests_dir]
      example.run
    ensure
      Servus.config.services_dir, Servus.config.tests_dir = original
    end

    # The spec mirrors the source directory, without the leading `app/`.
    it "follows config.services_dir and config.tests_dir" do
      Servus.config.services_dir = "app/operations"
      Servus.config.tests_dir = "test"

      generate(Servus::Generators::ServiceGenerator, "generated/settle_ledger")

      expect(File).to exist(File.join(root, "app/operations/generated/settle_ledger/service.rb"))
      expect(File).to exist(File.join(root, "test/operations/generated/settle_ledger/service_spec.rb"))
    end
  end

  describe "where an event's and a guard's files go" do
    around do |example|
      original = [Servus.config.events_dir, Servus.config.guards_dir]
      example.run
    ensure
      Servus.config.events_dir, Servus.config.guards_dir = original
    end

    it "follows config.events_dir and config.guards_dir" do
      Servus.config.events_dir = "app/happenings"
      Servus.config.guards_dir = "app/policies"

      generate(Servus::Generators::EventGenerator, "generated/ledger_settled")
      generate(Servus::Generators::GuardGenerator, "generated/vault_unsealed")

      expect(File).to exist(File.join(root, "app/happenings/generated/ledger_settled_event.rb"))
      expect(File).to exist(File.join(root, "spec/happenings/generated/ledger_settled_event_spec.rb"))
      expect(File).to exist(File.join(root, "app/policies/generated/vault_unsealed_guard.rb"))
      expect(File).to exist(File.join(root, "spec/policies/generated/vault_unsealed_guard_spec.rb"))
    end
  end

  describe "bin/rails destroy" do
    # `destroy` runs the same generator backwards.
    it "removes what the generator wrote" do
      generate(Servus::Generators::ServiceGenerator, "generated/settle_ledger")
      Servus::Generators::ServiceGenerator.start(%w[generated/settle_ledger --quiet],
                                                 destination_root: root, behavior: :revoke)

      expect(Dir[File.join(root, "**/*.rb")]).to be_empty
    end
  end

  describe "servus:event" do
    it "keeps the namespace in the path and nests the class in it" do
      generate(Servus::Generators::EventGenerator, "generated/ledger_settled")

      event = generated("app/events/generated/ledger_settled_event.rb")

      expect(event).to include("module Generated\n")
      expect(event).to include("class LedgerSettledEvent < Servus::Event")
      expect(File).to exist(File.join(root, "spec/events/generated/ledger_settled_event_spec.rb"))
    end

    # `LedgerSettledEvent` and `ledger_settled` name the same event.
    it "does not repeat a suffix the name already has" do
      generate(Servus::Generators::EventGenerator, "LedgerSettledEvent")

      expect(File).to exist(File.join(root, "app/events/ledger_settled_event.rb"))
      expect(generated("app/events/ledger_settled_event.rb")).to include("class LedgerSettledEvent <")
    end
  end

  describe "servus:guard" do
    it "keeps the namespace in the path and nests the class in it" do
      generate(Servus::Generators::GuardGenerator, "generated/vault_unsealed")

      guard = generated("app/guards/generated/vault_unsealed_guard.rb")

      expect(guard).to include("module Generated\n")
      expect(guard).to include("class VaultUnsealedGuard < Servus::Guard")
      expect(File).to exist(File.join(root, "spec/guards/generated/vault_unsealed_guard_spec.rb"))
    end

    it "does not repeat a suffix the name already has" do
      generate(Servus::Generators::GuardGenerator, "VaultUnsealedGuard")

      expect(File).to exist(File.join(root, "app/guards/vault_unsealed_guard.rb"))
    end

    # Load the generated guard and it is a working guard: it defines
    # `verify`, and passes until its condition is written. Services call it
    # by name, so it defines no methods anywhere else.
    it "generates a guard that works" do
      generate(Servus::Generators::GuardGenerator, "generated/ledger_balanced")
      load File.join(root, "app/guards/generated/ledger_balanced_guard.rb")

      expect(Generated::LedgerBalancedGuard.instance_method(:verify).owner).to eq(Generated::LedgerBalancedGuard)
      expect(Generated::LedgerBalancedGuard.passes?).to be(true)
      expect(Generated::LedgerBalancedGuard.enforce!).to be_nil
    end
  end

  describe "--no-docs" do
    # The generated files carry comments that explain each part. --no-docs
    # leaves them out, for a team that knows the shape already. The schema is
    # code, not documentation, so it stays.
    it "leaves the comments out of a service, and keeps its schema" do
      generate(Servus::Generators::ServiceGenerator, "generated/settle_ledger", "--no-docs")

      service = generated("app/services/generated/settle_ledger/service.rb")

      expect(service.lines.grep(/^\s*#(?! frozen)/).grep_v(/TODO/)).to be_empty
      expect(service).to include("schema(")
    end

    it "leaves the comments out of a guard and an event" do
      generate(Servus::Generators::GuardGenerator, "generated/vault_unsealed", "--no-docs")
      generate(Servus::Generators::EventGenerator, "generated/ledger_settled", "--no-docs")

      [generated("app/guards/generated/vault_unsealed_guard.rb"),
       generated("app/events/generated/ledger_settled_event.rb")].each do |file|
        expect(file.lines.grep(/^\s*#(?! frozen)/).grep_v(/TODO/)).to be_empty
      end
    end
  end

  describe "everything they write" do
    # Whatever the name and options, the output is valid Ruby that ends with a
    # newline.
    it "parses" do
      generate(Servus::Generators::ServiceGenerator, "generated/a/b/deep", "one:string", "two:integer")
      generate(Servus::Generators::EventGenerator, "generated/deep_done")
      generate(Servus::Generators::GuardGenerator, "generated/deep_enough")

      files = Dir[File.join(root, "**/*.rb")]

      expect(files.size).to eq(6)
      files.each do |file|
        expect { RubyVM::InstructionSequence.compile_file(file) }.not_to raise_error
        expect(File.read(file)).to end_with("end\n")
      end
    end
  end
end
