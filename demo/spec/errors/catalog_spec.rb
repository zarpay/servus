# frozen_string_literal: true

require "rails_helper"
require "tmpdir"

# =============================================================================
# The error catalog — how it is read and how codes are found
# =============================================================================
#
# Features exercised:
#   - `config.errors_path` as a glob, `config.root`, Servus::Errors.files
#   - Servus::Errors.catalog: codes, entries, kinds
#   - Kinds: a custom one, a default with its status changed, the defaults,
#     listing them
#   - The catalog files being watched by Rails in development
#   - A code is always written in full: a short code is not looked up
#   - Servus::Errors::UnknownCodeError and its suggestion
#   - A String, or a kind, where a code belongs
#   - Servus::Errors.reload!
#   - A catalog that will not load: DuplicateCodeError, UnknownKindError
#   - The catalog's own codes for guards that declare none, and the codes
#     ApplicationService's rescue_from names
RSpec.describe Servus::Errors do
  let(:catalog) { described_class.catalog }

  # ---------------------------------------------------------------------------
  # Where the catalog is read from
  # ---------------------------------------------------------------------------
  describe "the files" do
    # The railtie sets `root` to Rails.root. Outside Rails it is the working
    # directory, and an app can set it.
    it "are found from config.root" do
      expect(Servus.config.root).to eq(Rails.root.to_s)
    end

    it "are every match of the glob in config.errors_path" do
      expect(described_class.files.map { |file| File.basename(file) })
        .to eq(%w[citadel.yml iron_bank.yml ledger.yml ravens.yml shared.yml treasury.yml])
    end

    it "are read into one catalog, with the codes Servus's own guards use" do
      expect(catalog.codes).to include(:record_not_found, :"treasury.insufficient_gold",
                                       :"iron_bank.loans.declined", :"servus.guards.presence")
    end

    it "remember which file each entry came from" do
      expect(catalog[:"ravens.unreachable"].source).to end_with("config/servus/errors/ravens.yml")
    end

    # The railtie adds them to the files Rails watches, so in development an
    # edit to the catalog is picked up by the next request, like an edit to a
    # locale file.
    it "are watched by Rails for changes" do
      expect(Rails.application.config.watchable_files).to include(*described_class.files)
    end
  end

  # ---------------------------------------------------------------------------
  # Kinds
  # ---------------------------------------------------------------------------
  describe "the kinds" do
    it "include the defaults, each with an HTTP status" do
      expect(catalog.kinds.status(:not_found)).to eq(404)
      expect(catalog.kinds.status(:conflict)).to eq(409)
      expect(catalog.kinds.status(:unavailable)).to eq(503)
    end

    # Declared under `kinds:` in config/servus/errors/shared.yml.
    it "include the one this app adds" do
      expect(catalog.kinds).to be_known(:attainted)
      expect(catalog.kinds.status(:attainted)).to eq(451)
    end

    # Every kind by name, and every kind with its status: what a docs page
    # or an API reference would list.
    it "can be listed" do
      expect(catalog.kinds.names).to include(*Servus::Errors::Kinds::DEFAULTS.keys, :attainted)
      expect(catalog.kinds.to_h).to include(not_found: 404, attainted: 451)
    end

    it "do not know a name nobody declared" do
      expect(catalog.kinds).not_to be_known(:teapot)
    end

    # The default is 408. shared.yml says 504.
    it "take a new status for a default" do
      expect(Servus::Errors::Kinds::DEFAULTS[:timeout]).to eq(408)
      expect(catalog.kinds.status(:timeout)).to eq(504)
    end

    # Rails is told the status of each kind, through the Servus::Failure
    # subclass for it. This is why an unhandled failure gets the right status.
    it "are what Servus::Failure answers with" do
      failure = Servus::Failure.for(Servus::Response.new(error: described_class.build(:upstream_timeout)))

      expect(failure).to be_a(Servus::Failure::Timeout)
      expect(failure.status).to eq(504)
      expect(ActionDispatch::ExceptionWrapper.rescue_responses["Servus::Failure::Attainted"]).to eq(451)
    end
  end

  # ---------------------------------------------------------------------------
  # Finding a code
  # ---------------------------------------------------------------------------
  #
  # A code is the full dotted path to its entry, wherever it is written: in
  # `failure`, in a guard's `error`, in `rescue_from use:`. Nothing is looked
  # up from the failing class's namespace.
  describe "looking up a code" do
    it "finds a full code from anywhere" do
      expect(described_class.build(:"treasury.insufficient_gold").code).to eq(:"treasury.insufficient_gold")
    end

    it "finds a top-level code by its name, which is its full code" do
      expect(described_class.build(:record_not_found).code).to eq(:record_not_found)
    end

    it "finds a code nested two groups deep by its full path" do
      expect(described_class.build(:"iron_bank.loans.defaulted", data: { house: "Reyne" }).kind).to eq(:conflict)
    end

    # A short code is not found, even from a service inside its group.
    it "does not find a short code, even from inside its group" do
      short = stub_const("Treasury::Short::Service", Class.new(ApplicationService) do
        schema arguments: { type: "object" }

        def call = failure(:insufficient_gold, data: { balance: 1, needed: 2 })
      end)

      expect { short.call }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"treasury.insufficient_gold"/)
    end

    # Nor is a dotted code relative to the namespace.
    it "does not find a dotted code relative to the namespace" do
      expect { described_class.build(:"loans.defaulted") }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"iron_bank.loans.defaulted"/)
    end
  end

  # ---------------------------------------------------------------------------
  # A code that is not there
  # ---------------------------------------------------------------------------
  #
  # Raised, not returned: a misspelt code is a mistake in the service, and it
  # should be found the first time the line runs.
  describe "an unknown code" do
    it "raises, and suggests the code it was probably meant to be" do
      expect { described_class.build(:insuficient_gold) }
        .to raise_error(Servus::Errors::UnknownCodeError,
                        ':insuficient_gold is not a code in the error catalog. ' \
                        'Did you mean :"treasury.insufficient_gold"?')
    end

    # Both codes that end in vault_sealed are offered.
    it "suggests every code with that short name" do
      expect { described_class.build(:vault_sealed) }
        .to raise_error(Servus::Errors::UnknownCodeError, /"citadel.vault_sealed", :"ledger.vault_sealed"/)
    end

    # A 1.x habit: text where the code goes. Text belongs in `message:`.
    it "raises for a String in the code's place" do
      expect { described_class.build("The vault is sealed") }
        .to raise_error(Servus::Errors::UnknownCodeError, /"The vault is sealed" is not a code/)
    end

    it "raises from inside a service the same way" do
      careless = stub_const("Treasury::Careless::Service", Class.new(ApplicationService) do
        schema arguments: { type: "object" }

        def call = failure(:house_atainted)
      end)

      expect { careless.call }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"treasury.house_attainted"/)
    end

    # A kind is not a code. The error says so, and points at `kind:`, which
    # is where a kind goes when matching.
    it "raises for a kind in the code's place, and says it is a kind" do
      expect { described_class.build(:not_found) }
        .to raise_error(Servus::Errors::UnknownCodeError, /:not_found is not a code .* It is a kind/)
    end
  end

  # ---------------------------------------------------------------------------
  # Reloading, and catalogs that will not load
  # ---------------------------------------------------------------------------
  #
  # These examples point Servus at catalog files written for the occasion,
  # then put the app's own catalog back.
  describe "reading the catalog again" do
    let(:directory) { Dir.mktmpdir("servus-catalog") }

    around do |example|
      path, loaded = Servus.config.errors_path, described_class.catalog
      example.run
    ensure
      Servus.config.errors_path = path
      described_class.catalog = loaded
      FileUtils.rm_rf(directory)
    end

    def write(name, yaml)
      File.write(File.join(directory, name), yaml)
      Servus.config.errors_path = File.join(directory, "*.yml")
    end

    # In Rails this happens at boot, and in development whenever a catalog
    # file changes. Anywhere else, reload! is how.
    it "picks up what the files say now" do
      write("wall.yml", "errors:\n  wall:\n    breached:\n      kind: internal\n")

      expect(described_class.reload!.codes).to include(:"wall.breached")
      expect(described_class.catalog.codes).not_to include(:"treasury.insufficient_gold")
    end

    # A path that matches nothing is not a mistake: the app has no catalog,
    # and failures name kinds. Servus's own codes are always there.
    it "is only Servus's own codes when no file matches" do
      Servus.config.errors_path = File.join(directory, "*.yml")

      expect(described_class.reload!.codes).to all(satisfy { |code| code.to_s.start_with?("servus.") })
    end

    # When two files give one kind a status, the later file wins. A new kind
    # declared in one file can be used by an entry in another.
    it "merges the kinds of every file" do
      write("a.yml", "kinds:\n  frostbitten: 418\n")
      write("b.yml", "kinds:\n  frostbitten: 425\nerrors:\n  too_cold:\n    kind: frostbitten\n")

      expect(described_class.reload!.kinds.status(:frostbitten)).to eq(425)
    end

    it "refuses a code declared twice, and names both files" do
      write("a.yml", "errors:\n  wall:\n    breached:\n      kind: internal\n")
      write("b.yml", "errors:\n  wall:\n    breached:\n      kind: conflict\n")

      expect { described_class.reload! }
        .to raise_error(Servus::Errors::DuplicateCodeError, %r{wall\.breached is declared in both .*/a\.yml and .*/b\.yml})
    end

    it "refuses an entry whose kind is not defined, and lists the kinds that are" do
      write("a.yml", "errors:\n  wall:\n    breached:\n      kind: catastrophic\n")

      expect { described_class.reload! }
        .to raise_error(Servus::Errors::UnknownKindError, /wall\.breached has unknown kind catastrophic\. Known: .*not_found/)
    end

    # One rescue covers both. In Rails neither is rescued: the app does not
    # boot with a broken catalog.
    it "raises both as InvalidCatalogError" do
      expect(Servus::Errors::DuplicateCodeError).to be < Servus::Errors::InvalidCatalogError
      expect(Servus::Errors::UnknownKindError).to be < Servus::Errors::InvalidCatalogError
    end

    # A reload that fails leaves the catalog that was loaded in place.
    it "keeps the last good catalog when a reload fails" do
      before = described_class.catalog
      write("a.yml", "errors:\n  wall:\n    breached:\n      kind: catastrophic\n")

      expect { described_class.reload! }.to raise_error(Servus::Errors::InvalidCatalogError)
      expect(described_class.catalog).to equal(before)
    end
  end

  # ---------------------------------------------------------------------------
  # Every failure has a code
  # ---------------------------------------------------------------------------
  #
  # There is no failure without a catalog code. Where nothing names one,
  # Servus's own catalog does.
  describe "a failure with no code of its own" do
    # A guard without `error` fails with :"servus.guards.failed".
    let(:codeless_guard) do
      Class.new(Servus::Guard) do
        def test? = false
      end
    end

    it "is servus.guards.failed for a guard that declares no code" do
      error = codeless_guard.new.error

      expect(error.code).to eq(:"servus.guards.failed")
      expect(error.kind).to eq(:unprocessable)
      expect(error.message).to eq("A precondition was not met")
    end

    it "is the declared code for a guard that declares one, and Servus's own" do
      expect(LoyalHouseGuard.new(house: build(:house, :rebellious)).error.code).to eq(:disloyal_house)
      expect(Servus::Guards::PresenceGuard.new(name: nil).error.code).to eq(:"servus.guards.presence")
    end

    # ApplicationService maps Timeout::Error with `use: :upstream_timeout`,
    # a catalog code whose kind is timeout.
    it "is the catalogued code a rescue_from names" do
      slow = stub_const("Ravens::Slow::Service", Class.new(ApplicationService) do
        schema arguments: { type: "object" }

        def call = raise(Timeout::Error)
      end)

      expect(slow.call).to be_service_failure(:upstream_timeout)
      expect(slow.call.error.kind).to eq(:timeout)
    end

    it "is refused for a rescue_from that names a kind" do
      kindly = stub_const("Ravens::Kindly::Service", Class.new(ApplicationService) do
        schema arguments: { type: "object" }
        rescue_from ArgumentError, use: :unprocessable

        def call = raise(ArgumentError)
      end)

      expect { kindly.call }.to raise_error(Servus::Errors::UnknownCodeError, /It is a kind/)
    end
  end
end
