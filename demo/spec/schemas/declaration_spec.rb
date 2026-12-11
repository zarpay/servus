# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Declaring schemas on a class, and the registry's lifecycle
# =============================================================================
#
# Features exercised:
#   - Service.schema_for, the only reader, and Service.schema_types
#   - What `schema` refuses: a nil schema and an unknown kind
#   - Schema inheritance from a base class
#   - Recompilation when a fragment a schema refers to is registered again
#   - Servus::Schema.generation, .cache, .snapshot, .restore and .reset!
#   - The remaining registry errors: a blank key, malformed refs, a path that
#     runs into a value, a schema nested too deep
#   - SchemaCatalog, the app's own reader of all of the above
#
# spec/schemas/registry_spec.rb covers registering, fetching and compiling
# fragments.
RSpec.describe "schema declarations" do
  describe "reading a service's schemas" do
    it "returns a compiled schema, refs resolved, for a kind" do
      schema = Ravens::BroadcastDecree::Service.schema_for(:arguments)

      expect(schema.dig("properties", "house_id")).to include("type" => "integer", "minimum" => 1)
      expect(schema.to_json).not_to include("$ref")
    end

    it "accepts the kind as a String" do
      expect(Ravens::BroadcastDecree::Service.schema_for("arguments"))
        .to equal(Ravens::BroadcastDecree::Service.schema_for(:arguments))
    end

    # schema_for is the one way to read a schema: there is no
    # `arguments_schema` or other reader per kind.
    it "has no reader per kind" do
      expect(Ravens::BroadcastDecree::Service).not_to respond_to(:arguments_schema)
      expect(DecreeBroadcastEvent).not_to respond_to(:payload_schema)
    end

    it "returns nil for a kind the service does not declare" do
      expect(Ravens::BroadcastDecree::Service.schema_for(:decline)).to be_nil
    end

    it "raises for a kind that does not exist" do
      expect { Ravens::BroadcastDecree::Service.schema_for(:payload) }
        .to raise_error(ArgumentError, /unknown schema type "payload". Valid: arguments, result, failure, stream/)
    end

    it "lists the kinds a service can declare, and the one an event can" do
      expect(Ravens::BroadcastDecree::Service.schema_types).to eq(%i[arguments result failure stream])
      expect(DecreeBroadcastEvent.schema_types).to eq(%i[payload])
    end
  end

  describe "what `schema` refuses" do
    # A nil is usually a lookup that declined. Accepting it would leave the
    # class unvalidated without a word.
    it "rejects a nil schema" do
      expect { Class.new(ApplicationService) { schema arguments: nil } }
        .to raise_error(ArgumentError, /declared a nil arguments schema/)
    end

    it "rejects a kind the class does not have" do
      expect { Class.new(ApplicationService) { schema payload: { type: "object" } } }
        .to raise_error(ArgumentError, /unknown schema kind :payload/)
    end
  end

  # ---------------------------------------------------------------------------
  # Inheritance
  # ---------------------------------------------------------------------------
  describe "inheriting schemas" do
    let(:child) do
      Class.new(Ravens::CourierService) { schema arguments: { type: "object", required: %w[message] } }
    end

    it "uses the base class's schema for a kind the subclass does not declare" do
      expect(child.schema_for(:result)).to eq(Ravens::CourierService.schema_for(:result))
    end

    it "keeps its own schema for the kind it declares" do
      expect(child.schema_for(:arguments)).to include("required" => %w[message])
      expect(Ravens::CourierService.schema_for(:arguments)).to be_nil
    end

    it "replaces the base class's schema when it declares the same kind" do
      own = Class.new(Ravens::CourierService) { schema result: { type: "object", required: %w[seal] } }

      expect(own.schema_for(:result)).to include("required" => %w[seal])
      expect(Ravens::CourierService.schema_for(:result)["required"]).to include("ravens_sent")
    end
  end

  # ---------------------------------------------------------------------------
  # The registry's lifecycle
  # ---------------------------------------------------------------------------
  describe "registering a fragment again", :schema_registry do
    let(:stricter_core) do
      WesterosSchemas::CORE.deep_merge("$defs" => { "record_id" => { "minimum" => 1_000 } })
    end

    # A compiled schema is kept until the registry changes. Then it is built
    # again, so a service never validates against a stale fragment.
    it "recompiles the schemas that refer to it" do
      before = Ravens::BroadcastDecree::Service.schema_for(:arguments)

      Servus::Schema.register("core", stricter_core)

      expect(before.dig("properties", "house_id", "minimum")).to eq(1)
      expect(Ravens::BroadcastDecree::Service.schema_for(:arguments).dig("properties", "house_id", "minimum"))
        .to eq(1_000)
    end

    it "validates against the new fragment from then on" do
      Servus::Schema.register("core", stricter_core)

      expect { Ravens::BroadcastDecree::Service.call(house_id: 5, message: "Hello") }
        .to raise_error(Servus::InvalidArgumentsError, %r{/house_id})
    end

    it "moves the registry to a new generation" do
      expect { Servus::Schema.register("core", stricter_core) }.to change(Servus::Schema, :generation).by(1)
    end

    it "does not, when the fragment is the same as before" do
      expect { Servus::Schema.register("core", WesterosSchemas::CORE) }.not_to change(Servus::Schema, :generation)
    end
  end

  describe "the resolution cache", :schema_registry do
    it "keeps each resolved ref, and is emptied when the registry changes" do
      Servus::Schema.resolve("houses", "$defs", "summary")
      expect(Servus::Schema.cache.size).to be_positive

      Servus::Schema.cache.invalidate!

      expect(Servus::Schema.cache.size).to eq(0)
    end

    it "counts its invalidations as the registry's generation" do
      expect(Servus::Schema.cache.generation).to eq(Servus::Schema.generation)
    end
  end

  # spec/support/schema_registry.rb is built on these three.
  describe "snapshot, restore and reset!" do
    it "puts the registry back as it was" do
      snapshot = Servus::Schema.snapshot

      Servus::Schema.register("dragons", { "type" => "string" })
      Servus::Schema.restore(snapshot)

      expect(Servus::Schema.keys).to contain_exactly("core", "houses")
    end

    it "empties the registry", :schema_registry do
      Servus::Schema.reset!

      expect(Servus::Schema.keys).to eq([])
    end

    it "names the cause when nothing is registered at all", :schema_registry do
      Servus::Schema.reset!

      expect { Servus::Schema.fetch("core") }
        .to raise_error(Servus::Schema::UnknownKeyError, /no schema fragments are registered/)
    end
  end

  # ---------------------------------------------------------------------------
  # The rest of the errors
  # ---------------------------------------------------------------------------
  describe "what the registry refuses" do
    it "rejects a blank key" do
      expect { Servus::Schema.register(" ", { "type" => "string" }) }
        .to raise_error(Servus::Schema::InvalidKeyError, /cannot be blank/)
    end

    it "rejects a path that runs into a value which is not a Hash" do
      expect { Servus::Schema.fetch("core", "$defs", "record_id", "type", "format") }
        .to raise_error(Servus::Schema::RefNotFoundError, /format/)
    end

    it "rejects a $ref that is not a String" do
      expect { Servus::Schema.compile({ "$ref" => 42 }) }
        .to raise_error(Servus::Schema::InvalidRefError, /\$ref must be a String, got Integer/)
    end

    it "rejects a $ref that names no fragment" do
      expect { Servus::Schema.compile({ "$ref" => "#/" }) }
        .to raise_error(Servus::Schema::InvalidRefError, /names no schema fragment key/)
    end

    it "says which schema it was compiling" do
      expect { Servus::Schema.compile({ "$ref" => "#/dragons" }, context: "the dragon schema") }
        .to raise_error(Servus::Schema::UnknownKeyError, /while compiling the dragon schema/)
    end

    it "stops at a schema nested deeper than it will follow" do
      bottomless = (1..150).reduce({ "type" => "string" }) { |inner, _| { "items" => inner } }

      expect { Servus::Schema.compile(bottomless) }
        .to raise_error(Servus::Schema::DepthExceededError, /nests more than 100 levels deep/)
    end

    it "has one parent class for all of them" do
      expect([Servus::Schema::InvalidKeyError, Servus::Schema::DepthExceededError].map(&:superclass).uniq)
        .to eq([Servus::Schema::Error])
    end
  end

  describe "compiling" do
    it "returns nil for no schema" do
      expect(Servus::Schema.compile(nil)).to be_nil
    end

    # A fragment may carry its own `$schema` and `$id`. They describe the
    # fragment as a document, so they are dropped where it is inlined.
    it "drops a fragment's document metadata where it is referenced", :schema_registry do
      Servus::Schema.register("sigil", { "$schema" => "http://json-schema.org/draft-06/schema#",
                                         "$id" => "https://westeros.example/sigil", "type" => "string" })

      expect(Servus::Schema.compile({ "properties" => { "sigil" => { "$ref" => "#/sigil" } } }))
        .to eq("properties" => { "sigil" => { "type" => "string" } })
    end
  end

  # ---------------------------------------------------------------------------
  # The app's reader
  # ---------------------------------------------------------------------------
  describe SchemaCatalog do
    it "holds every fragment, compiled" do
      expect(described_class.to_h[:fragments].keys).to contain_exactly("core", "houses")
      expect(described_class.to_h[:fragments].to_json).not_to include("$ref")
    end

    it "holds the schemas each service declares, by kind" do
      schemas = described_class.to_h[:services]

      expect(schemas["Ravens::BroadcastDecree::Service"].keys).to eq(%i[arguments result])
      expect(schemas["Ravens::DispatchMessage::Service"].keys).to eq(%i[arguments])
      expect(schemas["Treasury::TransferGold::Service"][:arguments])
        .to eq(Treasury::TransferGold::Service.schema_for(:arguments))
    end

    it "is what `rake schemas:export` prints" do
      expect { run_task("schemas:export") }
        .to output(include('"Ravens::BroadcastDecree::Service"', '"fragments"')).to_stdout
    end
  end
end
