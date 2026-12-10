# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# lazily — a record, or the value to find it by
# =============================================================================
#
# Features exercised:
#   - By id (the default `by:`), and with a record passed in, which is used as
#     it is, without a query
#   - `by:` another column, alone and over an Array
#   - `optional: true`: nil, and a value that finds nothing, both resolve to nil
#   - Arrays: resolved with `where`, silently leaving out what is missing
#   - A missing record: ActiveRecord::RecordNotFound, which ApplicationService
#     answers with `record_not_found`; a nil one: Lazily's NotFoundError
#   - Resolvers declared in a parent and inherited, next to ones a subclass adds
#   - Memoized once per call, and only run when read
#
# Subjects: CampaignService's `lazily :house` (inherited by MusterHost and
# LaySiege), LaySiege's `allies` (by name, Array) and `war_chest` (optional),
# ClaimThrone's `claimant` (by name) and `rival` (by name, optional), and
# CollectTithes' `vaults` (Array of ids).
RSpec.describe "Proving::Services: lazily" do
  let!(:stark) { create(:house, name: "Stark") }
  let(:muster) { Proving::Services::MusterHost::Service }
  let(:siege)  { Proving::Services::LaySiege::Service }
  let(:claim)  { Proving::Services::ClaimThrone::Service }

  def queries_during
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  describe "by id" do
    it "finds the record for an id" do
      expect(muster.call(house: stark.id, banners: %w[Umber]).data.house).to eq("Stark")
    end

    it "uses a record passed in as it is, with no query for it" do
      queries = queries_during { muster.call(house: stark, banners: %w[Umber]) }

      expect(queries).to eq(0)
    end

    it "queries once for an id" do
      queries = queries_during { muster.call(house: stark.id, banners: %w[Umber]) }

      expect(queries).to eq(1)
    end

    it "fails with record_not_found for an id no record has, keeping the exception" do
      result = muster.call(house: 0, banners: %w[Umber])

      expect(result).to be_service_failure(:record_not_found)
      expect(result.error.cause).to be_a(ActiveRecord::RecordNotFound)
    end

    # The schema allows an integer or an object, so a String id is refused
    # before `lazily` sees it.
    it "is refused by the schema for a String id" do
      expect { muster.call(house: stark.id.to_s, banners: %w[Umber]) }.to raise_error(Servus::InvalidArgumentsError)
    end

    # A record of another model is not the record `lazily` finds, so it is
    # handed to `find` as a value, which ActiveRecord refuses.
    it "raises for a record of another model" do
      vault = create(:vault, house: stark)

      expect { muster.call(house: vault, banners: %w[Umber]) }
        .to raise_error(ArgumentError, /passing an instance of ActiveRecord::Base to `find`/)
    end
  end

  describe "nil, for a required resolver" do
    # CampaignService's schema allows an integer or an object, not null.
    it "is refused by the schema before lazily sees it" do
      expect { muster.call(house: nil, banners: %w[Umber]) }.to raise_error(Servus::InvalidArgumentsError)
    end

    it "raises Lazily's NotFoundError when the schema lets nil through, and the service maps it" do
      klass = stub_const("ProvingSpec::NilHouse", Class.new(Proving::Services::CampaignService) do
        schema arguments: { type: "object", properties: { house: {} } }
        def call = success(house: house.name)
      end)

      result = klass.call(house: nil)

      expect(result).to be_service_failure(:record_not_found)
      expect(result.error.cause).to be_a(Servus::Extensions::Lazily::Errors::NotFoundError)
      expect(result.error.cause.message).to eq("Couldn't find House (house was nil)")
    end

    it "raises NotFoundError to the caller where nothing maps it" do
      klass = stub_const("ProvingSpec::Unmapped", Class.new(Servus::Base) do
        schema arguments: { type: "object", properties: { house: {} } }
        lazily :house, finds: House
        def call = success(house: house.name)
      end)

      expect { klass.call }.to raise_error(Servus::Extensions::Lazily::Errors::NotFoundError, /house was nil/)
    end
  end

  describe "by: another column" do
    it "finds the record by that column" do
      expect(claim.call(claimant: "Stark").data.ruler).to eq("Stark")
    end

    it "passes a record through as well" do
      expect(claim.call(claimant: stark).data.ruler).to eq("Stark")
    end

    it "fails with record_not_found for a value no record has" do
      result = claim.call(claimant: "Targaryen")

      expect(result).to be_service_failure(:record_not_found)
      expect(result.error.cause.message).to include("House")
    end
  end

  describe "optional: true" do
    it "resolves a rival left out to nil" do
      expect(claim.call(claimant: "Stark")).to be_service_success
    end

    it "resolves an explicit nil to nil" do
      expect(claim.call(claimant: "Stark", rival: nil)).to be_service_success
    end

    it "resolves a name no house has to nil, rather than failing" do
      expect(claim.call(claimant: "Stark", rival: "Targaryen")).to be_service_success
    end

    it "finds the record when there is one" do
      create(:house, name: "Lannister")

      expect(claim.call(claimant: "Stark", rival: "Lannister"))
        .to be_service_failure(:"proving_services.throne.claim_contested")
    end

    it "resolves an id with no record to nil, by id" do
      result = siege.call(house: stark, castle: "Riverrun", war_chest: 0, gold_dragons: 0)

      expect(result.data.war_chest).to be_nil
    end

    it "finds a vault by id, and takes one passed in" do
      vault = create(:vault, house: stark, gold_dragons: 700)

      expect(siege.call(house: stark, castle: "Riverrun", war_chest: vault.id).data.war_chest).to eq(700)
      expect(siege.call(house: stark, castle: "Riverrun", war_chest: vault).data.war_chest).to eq(700)
    end
  end

  describe "an Array" do
    before do
      create(:house, name: "Tully")
      create(:house, name: "Arryn")
    end

    it "finds every record named" do
      result = siege.call(house: stark, castle: "Riverrun", allies: %w[Tully Arryn], gold_dragons: 0)

      expect(result.data.allies).to eq(%w[Arryn Tully])
    end

    it "leaves out a name that finds nothing, rather than failing" do
      result = siege.call(house: stark, castle: "Riverrun", allies: %w[Tully Frey], gold_dragons: 0)

      expect(result.data.allies).to eq(%w[Tully])
    end

    it "is empty for the default []" do
      expect(siege.call(house: stark, castle: "Riverrun", gold_dragons: 0).data.allies).to eq([])
    end

    it "is a relation, even for an optional resolver" do
      # RollCall's `houses` is optional and by name.
      values = Proving::Services::RollCall::Service.call(houses: %w[Tully Frey]).data.to_a

      expect(values.map { |value| value[:house] }).to eq(%w[Tully])
    end

    it "finds by id for an Array of ids, leaving out an id with no record" do
      vaults = create_list(:vault, 2)
      crown  = create(:vault)

      missing = crown.id + 1_000

      result = Proving::Services::CollectTithes::Service.call(vaults: [*vaults.map(&:id), missing], crown_vault: crown.id, tithe: 10)

      expect(result.data.paid).to eq(2)
    end
  end

  describe "inheritance" do
    it "gives every subclass the parent's resolvers" do
      expect(muster.lazy_resolvers.keys).to eq(%i[house])
      expect(siege.lazy_resolvers.keys).to contain_exactly(:house, :allies, :war_chest)
    end

    it "keeps a subclass's resolvers off the parent" do
      expect(Proving::Services::CampaignService.lazy_resolvers.keys).to eq(%i[house])
    end

    it "resolves the inherited one in the subclass" do
      expect(siege.call(house: stark.id, castle: "Riverrun", gold_dragons: 0).data.house).to eq("Stark")
    end

    it "lets a subclass declare a name again, with options of its own" do
      klass = stub_const("ProvingSpec::Pardoned", Class.new(muster) do
        lazily :house, finds: House, optional: true

        def call = success(house: house&.name)
      end)

      expect(klass.lazy_resolvers[:house]).to include(optional: true)
      expect(muster.lazy_resolvers[:house]).to include(optional: false)
      expect(klass.call(house: 0).data.house).to be_nil
      expect(muster.call(house: 0, banners: %w[Umber])).to be_service_failure(:record_not_found)
    end
  end

  describe "when it runs" do
    it "queries once, however many times the reader is read" do
      # MusterHost reads `house` three times on success.
      expect(queries_during { muster.call(house: stark.id, banners: %w[Umber]) }).to eq(1)
    end

    it "does not query for a value that is never read" do
      # MusterHost fails in winter before it reads `house`.
      expect(queries_during { muster.call(house: 0, season: "winter") }).to eq(0)
    end
  end

  # `lazily` reads the argument's instance variable. With no property in the
  # schema there is no argument to pass.
  describe "a name the arguments schema does not list" do
    let(:klass) do
      stub_const("ProvingSpec::Unlisted", Class.new(ApplicationService) do
        schema arguments: { type: "object", properties: {} }
        lazily :house, finds: House, optional: true
        def call = success(house: house&.name)
      end)
    end

    it "cannot be passed" do
      expect { klass.call(house: stark.id) }.to raise_error(ArgumentError, "unknown keyword: :house")
    end

    it "resolves to nil" do
      expect(klass.call.data.house).to be_nil
    end
  end
end
