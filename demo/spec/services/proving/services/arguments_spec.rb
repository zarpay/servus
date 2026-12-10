# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Arguments come from the arguments schema
# =============================================================================
#
# Features exercised:
#   - Required and optional arguments, and static defaults
#   - A mutable default ([] and {}) copied into each call, never shared
#   - An argument the schema does not list, and a service with no schema
#   - A schema inherited whole, and one a subclass replaces
#   - A `$ref` to a shared fragment: the whole schema, and one property with
#     a `default` beside the `$ref`
#   - Private readers, and the instance variables behind them
#   - A reader that would collide with a method: the service's own (kept),
#     Ruby's public ones and Servus's own (refused), Kernel's private ones
#     (replaced inside the service)
#   - Servus::InitializerDefinedError, for a handwritten initialize and for
#     one a module such as Dry::Initializer brings
#
# The services under app/services/proving/services are the subjects. Where a
# rule is only visible in a service no app would write (a property called
# `display`), the class is written here, in the spec.
RSpec.describe "Proving::Services: arguments from the schema" do
  let(:stark) { create(:house, name: "Stark") }

  # A throwaway service, defined for one example. Readers are defined on a
  # class the first time it is called, so each example gets a fresh class.
  def service(parent = ApplicationService, &body)
    stub_const("ProvingSpec::Arguments#{SecureRandom.hex(4).upcase}", Class.new(parent, &body))
  end

  describe "required and optional arguments" do
    it "takes every required argument and runs" do
      result = Proving::Services::MusterHost::Service.call(house: stark, banners: %w[Karstark Umber])

      expect(result).to be_service_success
      expect(result.data.host).to eq(%w[Stark Karstark Umber])
    end

    it "refuses a call that leaves out a required argument" do
      expect { Proving::Services::MusterHost::Service.call(banners: %w[Umber]) }
        .to raise_error(Servus::InvalidArgumentsError, /missing required properties: house/)
    end

    it "refuses an argument of the wrong type" do
      expect { Proving::Services::MusterHost::Service.call(house: stark, banners: "Umber") }
        .to raise_error(Servus::InvalidArgumentsError, %r{/banners})
    end

    it "refuses a value outside the property's enum" do
      expect { Proving::Services::MusterHost::Service.call(house: stark, banners: %w[Umber], season: "monsoon") }
        .to raise_error(Servus::InvalidArgumentsError, %r{/season})
    end
  end

  describe "defaults" do
    it "gives each argument left out its schema default" do
      result = Proving::Services::MusterHost::Service.call(house: stark, banners: %w[Umber])

      expect(result.data.season).to eq("summer")
      expect(result.data.march_to).to eq("the Wall")
    end

    it "uses what the caller passes over the default" do
      result = Proving::Services::MusterHost::Service.call(
        house: stark, banners: %w[Umber], season: "spring", orders: { march_to: "the Twins" }
      )

      expect(result.data.season).to eq("spring")
      expect(result.data.march_to).to eq("the Twins")
    end

    # MusterHost's own default `banners: []` leads to the I18n-only failure.
    it "fails on the default [] for banners, as for an empty one" do
      result = Proving::Services::MusterHost::Service.call(house: stark)

      expect(result).to be_service_failure(:"proving_services.host.no_banners")
    end

    it "is nil for an argument with no default that was left out" do
      klass = service do
        schema arguments: { type: "object", properties: { sigil: { "type" => "string" } } }
        def call = success(sigil: sigil)
      end

      expect(klass.call.data.sigil).to be_nil
    end

    # The default applies only when the argument is left out. An explicit
    # nil is a value, the schema permitting it.
    it "is not used for an argument passed as nil" do
      klass = service do
        schema arguments: { type: "object", properties: { sigil: { "type" => %w[string null], "default" => "direwolf" } } }
        def call = success(sigil: sigil)
      end

      expect(klass.call.data.sigil).to eq("direwolf")
      expect(klass.call(sigil: nil).data.sigil).to be_nil
    end

    # A default is copied into each call. A service that changes its default
    # [] or {} changes only its own copy.
    describe "a mutable default" do
      let(:klass) do
        service do
          schema arguments: {
            type: "object",
            properties: {
              banners: { "type" => "array", "default" => [] },
              orders: { "type" => "object", "default" => {} }
            }
          }

          def call
            banners << "Umber"
            orders["march_to"] = "the Twins"
            success(banners: banners, orders: orders.to_h, ids: [banners.object_id, orders.object_id])
          end
        end
      end

      it "is not shared between calls" do
        first  = klass.call
        second = klass.call

        expect(second.data.banners).to eq(["Umber"])
        expect(second.data.orders).to eq("march_to" => "the Twins")
        expect(first.data.ids).not_to eq(second.data.ids)
      end

      it "leaves the schema's default as it was declared" do
        klass.call

        expect(klass.schema_for(:arguments)["properties"]["banners"]["default"]).to eq([])
        expect(klass.schema_for(:arguments)["properties"]["orders"]["default"]).to eq({})
      end

      it "is not shared between threads either" do
        results = Array.new(8) { Thread.new { klass.call.data.banners } }.map(&:value)

        expect(results).to all(eq(["Umber"]))
      end
    end

    # A Hash default declared with Symbol keys arrives as the schema stores
    # it: a HashWithIndifferentAccess with String keys. A Hash the caller
    # passes arrives as it was passed. Reading by key works either way;
    # comparing to a Symbol-keyed Hash does not.
    it "keeps the keys of a Hash default as the caller would write them" do
      pending "gem bug: a Hash default arrives as a HashWithIndifferentAccess with String keys, unlike a passed Hash"

      klass = service do
        schema arguments: { type: "object", properties: { orders: { "type" => "object", "default" => { march_to: "the Wall" } } } }
        def call = success(same: orders == { march_to: "the Wall" }, klass: orders.class.name)
      end

      expect(klass.call.data.to_h).to eq(same: true, klass: "Hash")
    end

    it "is read by key whatever the Hash's class" do
      klass = service do
        schema arguments: { type: "object", properties: { orders: { "type" => "object", "default" => { march_to: "the Wall" } } } }
        def call = success(march_to: orders[:march_to])
      end

      expect(klass.call.data.march_to).to eq("the Wall")
    end
  end

  describe "an argument the schema does not list" do
    it "raises ArgumentError, as an unknown keyword does" do
      expect { Proving::Services::MusterHost::Service.call(house: stark, banners: %w[Umber], dragons: 3) }
        .to raise_error(ArgumentError, "unknown keyword: :dragons")
    end

    it "names every one of them" do
      expect { Proving::Services::MusterHost::Service.call(house: stark, dragons: 3, giants: 1) }
        .to raise_error(ArgumentError, "unknown keywords: :dragons, :giants")
    end

    # With additionalProperties: false the schema refuses it first.
    it "is a validation error when the schema forbids additional properties" do
      klass = service do
        schema arguments: { type: "object", additionalProperties: false, properties: { house: {} } }
        def call = success
      end

      expect { klass.call(house: 1, dragons: 3) }
        .to raise_error(Servus::InvalidArgumentsError, /dragons.*disallowed additional property/)
    end
  end

  describe "a service with no arguments schema" do
    let(:klass) do
      service do
        def call = success(houses: House.count)
      end
    end

    it "runs with no arguments" do
      expect(klass.call).to be_service_success
    end

    it "refuses any argument with ArgumentError" do
      expect { klass.call(house: 1) }.to raise_error(ArgumentError, "unknown keyword: :house")
    end
  end

  describe "an arguments schema with no properties" do
    it "takes no arguments either" do
      klass = service do
        schema arguments: { type: "object" }
        def call = success
      end

      expect(klass.call).to be_service_success
      expect { klass.call(house: 1) }.to raise_error(ArgumentError, "unknown keyword: :house")
    end
  end

  describe "inherited schemas" do
    it "gives a subclass with no schema its parent's arguments" do
      expect(Proving::Services::MusterHost::Service.schema_for(:arguments))
        .to eq(Proving::Services::CampaignService.schema_for(:arguments))
    end

    it "gives the subclass its parent's defaults" do
      expect(Proving::Services::MusterHost::Service.call(house: stark, banners: %w[Umber]).data.season).to eq("summer")
    end

    describe "a subclass with its own schema" do
      let(:siege) { Proving::Services::LaySiege::Service }

      it "takes what its own schema lists" do
        result = siege.call(house: stark, castle: "Riverrun", gold_dragons: 0)

        expect(result).to be_service_success
        expect(result.data.castle).to eq("Riverrun")
      end

      it "no longer takes the parent's arguments it does not list" do
        expect { siege.call(house: stark, castle: "Riverrun", season: "winter") }
          .to raise_error(ArgumentError, "unknown keyword: :season")
      end

      it "has no reader for them" do
        siege.call(house: stark, castle: "Riverrun", gold_dragons: 0)

        expect(siege.private_method_defined?(:season)).to be(false)
      end

      it "leaves the parent's schema as it was" do
        expect(Proving::Services::CampaignService.schema_for(:arguments)["properties"].keys)
          .to eq(%w[house banners orders season])
      end
    end

    it "defines a reader the subclass's own schema adds, on the subclass only" do
      parent = service do
        schema arguments: { type: "object", properties: { house: {} } }
        def call = success(house: house)
      end
      child = service(parent) do
        schema arguments: { type: "object", properties: { house: {}, castle: {} } }
        def call = success(house: house, castle: castle)
      end

      expect(child.call(house: "Stark", castle: "Winterfell").data.to_h).to eq(house: "Stark", castle: "Winterfell")
      expect(parent.call(house: "Tully").data.house).to eq("Tully")
      expect(parent.private_method_defined?(:castle)).to be(false)
    end
  end

  describe "shared fragments" do
    # HeraldHouse's whole arguments schema is `#/houses/$defs/summary`.
    describe "a schema that is a $ref" do
      let(:herald) { Proving::Services::HeraldHouse::Service }

      it "takes the fragment's properties as its arguments" do
        result = herald.call(id: stark.id, name: "Stark", standing: "loyal")

        expect(result).to be_service_success
        expect(result.data.announcement).to eq("House Stark, of standing loyal")
      end

      it "applies the fragment's required list" do
        expect { herald.call(id: stark.id, name: "Stark") }
          .to raise_error(Servus::InvalidArgumentsError, /missing required properties: standing/)
      end

      it "applies the fragments the fragment refers to" do
        expect { herald.call(id: stark.id, name: "Stark", standing: "sworn") }
          .to raise_error(Servus::InvalidArgumentsError, %r{/standing})
        expect { herald.call(id: 0, name: "Stark", standing: "loyal") }
          .to raise_error(Servus::InvalidArgumentsError, %r{/id})
      end

      it "refuses an argument the fragment does not list" do
        expect { herald.call(id: stark.id, name: "Stark", standing: "loyal", sigil: "direwolf") }
          .to raise_error(ArgumentError, "unknown keyword: :sigil")
      end
    end

    # LaySiege's `gold_dragons` is `#/core/$defs/gold_dragons` with a
    # `default` beside the `$ref`.
    describe "a property that is a $ref with a default beside it" do
      let(:siege) { Proving::Services::LaySiege::Service }

      it "takes the default from beside the $ref" do
        result = siege.call(house: stark, castle: "Riverrun", war_chest: create(:vault, house: stark))

        expect(result.data.gold_dragons).to eq(100)
      end

      it "applies the fragment's rules to a value passed" do
        expect { siege.call(house: stark, castle: "Riverrun", gold_dragons: -1) }
          .to raise_error(Servus::InvalidArgumentsError, %r{/gold_dragons})
      end
    end

    it "takes a default written in the fragment itself", :schema_registry do
      Servus::Schema.register("proving_levies", { "levy" => { "type" => "integer", "default" => 300 } })
      klass = service do
        schema arguments: { type: "object", properties: { levy: { "$ref" => "#/proving_levies/levy" } } }
        def call = success(levy: levy)
      end

      expect(klass.call.data.levy).to eq(300)
    end

    # Only the top-level `properties` become arguments. Properties declared
    # inside `allOf` pass the schema and are then refused as unknown.
    it "does not read properties from inside allOf" do
      klass = service do
        schema arguments: {
          allOf: [
            { "$ref" => "#/houses/$defs/summary" },
            { type: "object", properties: { herald: { "type" => "string" } } }
          ]
        }
        def call = success
      end

      expect { klass.call(id: 1, name: "Stark", standing: "loyal", herald: "Jory") }
        .to raise_error(ArgumentError, "unknown keywords: :id, :name, :standing, :herald")
    end
  end

  describe "readers and instance variables" do
    let(:klass) do
      service do
        schema arguments: { type: "object", properties: { house: {}, castle: { "default" => "Winterfell" } } }
        def call = success(reader: castle, variable: @castle, house: house)
      end
    end

    it "sets an instance variable and a reader for each property" do
      expect(klass.call(house: "Stark").data.to_h).to eq(reader: "Winterfell", variable: "Winterfell", house: "Stark")
    end

    it "keeps the readers private" do
      klass.call(house: "Stark")

      expect(klass.private_method_defined?(:castle)).to be(true)
      expect(klass.public_method_defined?(:castle)).to be(false)
    end

    it "defines the readers the first time the service is called, not when it loads" do
      expect(klass.private_method_defined?(:castle)).to be(false)

      klass.call(house: "Stark")

      expect(klass.private_method_defined?(:castle)).to be(true)
    end

    it "builds every reader when the first calls come from many threads at once" do
      properties = (1..30).to_h { |i| ["levy_#{i}", { "type" => "integer", "default" => i }] }
      klass = service do
        schema arguments: { type: "object", properties: properties }
        define_method(:call) { success(total: (1..30).sum { |i| send(:"levy_#{i}") }) }
      end

      totals = Array.new(8) { Thread.new { klass.call.data.total } }.map(&:value)

      expect(totals).to all(eq(465))
    end
  end

  describe "a reader that collides with a method" do
    # HeraldHouse defines `name`, and its schema has a `name` property.
    it "keeps the service's own method, and the variable holds the argument" do
      result = Proving::Services::HeraldHouse::Service.call(id: stark.id, name: "Stark", standing: "loyal")

      expect(result.data.announcement).to start_with("House Stark,")
    end

    it "keeps a lazily resolver over the plain reader" do
      result = Proving::Services::MusterHost::Service.call(house: stark.id, banners: %w[Umber])

      expect(result.data.house).to eq("Stark")
    end

    it "refuses a property that would replace a public method every object has" do
      %w[display hash method class presence].each do |name|
        klass = service do
          schema arguments: { type: "object", properties: { name => {} } }
          def call = success
        end

        expect { klass.call }.to raise_error(ArgumentError, /argument named "#{name}", which would replace Object##{name}/)
      end
    end

    it "refuses a property that would replace a method Servus gives every service" do
      { "success" => "Servus::Support::Outcomes", "failure" => "Servus::Support::Outcomes",
        "logger" => "Servus::Base", "stream" => "Servus::Base" }.each do |name, owner|
        klass = service do
          schema arguments: { type: "object", properties: { name => {} } }
          def call = nil
        end

        expect { klass.call }.to raise_error(ArgumentError, /which would replace #{owner}##{name}/)
      end
    end

    it "refuses a property that is not a Ruby name" do
      %w[Gold gold-dragons 7kingdoms].each do |name|
        klass = service do
          schema arguments: { type: "object", properties: { name => {} } }
          def call = success
        end

        expect { klass.call }.to raise_error(ArgumentError, /argument named "#{name}", which is not a valid Ruby name/)
      end
    end

    # Kernel's private methods are not on every object's public surface, so a
    # property may take the name. Inside the service, the reader wins.
    it "lets a property take the name of a private Kernel method, which the reader replaces" do
      klass = service do
        schema arguments: { type: "object", properties: { format: { "type" => "string" } } }
        def call = success(format: format)
      end

      expect(klass.call(format: "scroll").data.format).to eq("scroll")
    end
  end

  describe "Servus::InitializerDefinedError" do
    it "is raised for a service that writes initialize, the first time it is called" do
      klass = service do
        schema arguments: { type: "object", properties: { house: {} } }
        def initialize(house:) = (@house = house)
        def call = success
      end

      expect { klass.call(house: "Stark") }
        .to raise_error(Servus::InitializerDefinedError, /defines its own initialize \(in ProvingSpec::Arguments/)
    end

    it "is raised even when initialize calls super" do
      klass = service do
        def initialize(**) = super
        def call = success
      end

      expect { klass.call }.to raise_error(Servus::InitializerDefinedError)
    end

    # Dry::Initializer is not in this app. This module does what it does:
    # `extend`ing it includes a module that defines initialize.
    describe "an initialize brought by a module, as Dry::Initializer does" do
      let(:dry_style) do
        Module.new do
          def self.extended(base)
            initializer = Module.new do
              def initialize(**options)
                options.each { |key, value| instance_variable_set(:"@#{key}", value) }
              end
            end
            base.include(initializer)
          end
        end
      end

      it "is refused, naming the module the initialize is in" do
        mod = dry_style
        klass = service do
          extend mod
          schema arguments: { type: "object", properties: { house: {} } }
          def call = success
        end

        expect { klass.call(house: "Stark") }.to raise_error(Servus::InitializerDefinedError, /\(in #<Module/)
      end

      it "is refused for every subclass of a base that has it" do
        mod = dry_style
        base = service { extend mod }
        child = service(base) { def call = success }

        expect { child.call }.to raise_error(Servus::InitializerDefinedError)
      end

      it "is refused when prepended as well" do
        klass = service do
          prepend(Module.new { def initialize(**) = super })
          def call = success
        end

        expect { klass.call }.to raise_error(Servus::InitializerDefinedError)
      end
    end

    # The arguments are checked first; the service is built after.
    it "comes after the arguments are checked" do
      klass = service do
        schema arguments: { type: "object", required: %w[house], properties: { house: {} } }
        def initialize(**) = nil
        def call = success
      end

      expect { klass.call }.to raise_error(Servus::InvalidArgumentsError)
    end

    # It is raised while the service is built, before `call` runs, so no
    # rescue_from turns it into a failure.
    it "is not turned into a failure by a rescue_from StandardError" do
      klass = service do
        rescue_from StandardError, use: :record_not_found
        def initialize(**) = nil
        def call = success
      end

      expect { klass.call }.to raise_error(Servus::InitializerDefinedError)
    end
  end
end
