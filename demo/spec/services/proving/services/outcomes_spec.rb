# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Responses, declines, and the schemas that check them
# =============================================================================
#
# Features exercised:
#   - Servus::Response: completed? / declined?, data by method and by key, nil data
#   - `decline` from `call`, from a private method, inside a block, and in a
#     service another service calls
#   - Codes, groups and kinds: what `decline` takes, and what `matches?` takes
#   - `data:` checked against the catalog entry's data schema
#   - `message:`, catalog messages, I18n messages and their translations
#   - A result schema and a decline schema with draft-07 `if`/`then`/`else`
RSpec.describe "Proving::Services: responses and declines" do
  let!(:stark) { create(:house, name: "Stark") }
  let(:muster) { Proving::Services::MusterHost::Service }
  let(:claim)  { Proving::Services::ClaimThrone::Service }

  def service(&body)
    stub_const("ProvingSpec::Outcome#{SecureRandom.hex(4).upcase}", Class.new(ApplicationService, &body))
  end

  describe "Servus::Response" do
    subject(:result) { muster.call(house: stark, banners: %w[Karstark Umber], orders: { march_to: "the Twins" }) }

    it "completes, and not a decline" do
      expect(result.completed?).to be(true)
      expect(result.declined?).to be(false)
      expect(result.reason).to be_nil
    end

    it "reads the data by method" do
      expect(result.data.house).to eq("Stark")
      expect(result.data.swords).to eq(1_500)
      expect(result.data.march_to).to eq("the Twins")
    end

    it "reads the data by key, as the Hash the service built" do
      expect(result.data[:house]).to eq("Stark")
      expect(result.data.to_h).to include(host: %w[Stark Karstark Umber], season: "summer")
    end

    # The service built the Hash with Symbol keys. The method reader finds a
    # String key as well, but `[]` is the Hash's own and does not.
    it "reads a Symbol key by method, but not by its String" do
      expect(result.data.respond_to?(:house)).to be(true)
      expect(result.data["house"]).to be_nil
    end

    it "wraps a Hash inside an Array" do
      data = service { def call = complete(roll: [{ house: "Stark" }, { house: "Tully" }]) }.call.data

      expect(data.roll.map(&:house)).to eq(%w[Stark Tully])
    end

    # A key named like a Hash method is read as the key. Only a method Ruby
    # gives every object, such as `display`, is not.
    it "reads a key named like a Hash method as the key" do
      data = service { def call = complete(count: 3, size: "large", first: "Stark", key: "iron") }.call.data

      expect([data.count, data.size, data.first, data.key]).to eq([3, "large", "Stark", "iron"])
    end

    it "raises NoMethodError for a key it does not have" do
      expect { result.data.dragons }.to raise_error(NoMethodError)
    end

    it "has nil data for a completed call with none" do
      expect(service { def call = complete }.call.data).to be_nil
    end

    it "keeps data that is not a Hash as it is" do
      expect(service { def call = complete([1, 2]) }.call.data).to eq([1, 2])
      expect(service { def call = complete("Winter") }.call.data).to eq("Winter")
    end

    describe "a decline" do
      subject(:declined) { muster.call(house: stark, season: "winter") }

      it "is a decline, and not a completed call" do
        expect(declined.declined?).to be(true)
        expect(declined.completed?).to be(false)
      end

      it "has nil data, the detail being on the reason" do
        expect(declined.data).to be_nil
        expect(declined.reason).to be_a(Servus::Reason)
      end
    end
  end

  describe "decline, from where it is called" do
    it "ends the service from call" do
      expect(muster.call(house: stark, season: "winter")).to be_declined(:"proving_services.host.winter_march")
    end

    it "ends the service from a private method, with no return in call" do
      expect(muster.call(house: stark)).to be_declined(:"proving_services.host.no_banners")
    end

    it "ends the service from a deeper private method" do
      create(:house, name: "Lannister")

      expect(claim.call(claimant: "Stark", rival: "Lannister")).to be_declined(:"proving_services.throne.claim_contested")
    end

    it "ends the service from inside a block, running ensure but not rescue" do
      log = []
      klass = service do
        define_method(:call) do
          %w[Stark Tully].each do |house|
            begin
              decline(:record_not_found) if house == "Tully"
              log << house
            rescue StandardError
              log << :rescued
            ensure
              log << :ensured
            end
          end
          log << :after
          complete
        end
      end

      expect(klass.call).to be_declined(:record_not_found)
      expect(log).to eq(["Stark", :ensured, :ensured])
    end

    # A decline in a called service ends only that service. The caller gets
    # a declined response and carries on.
    it "ends only the service it is called in" do
      inner = muster
      klass = service do
        define_method(:call) do
          winter = inner.call(house: House.find_by!(name: "Stark"), season: "winter")
          complete(inner_declined: winter.declined?, code: winter.reason.code)
        end
      end

      expect(klass.call.data.to_h).to eq(inner_declined: true, code: :"proving_services.host.winter_march")
    end
  end

  describe "codes, groups and kinds" do
    subject(:reason) { muster.call(house: stark, season: "winter").reason }

    it "has the full code and the kind of its entry" do
      expect(reason.code).to eq(:"proving_services.host.winter_march")
      expect(reason.kind).to eq(:conflict)
      expect(Servus::Codes.catalog.kinds.status(reason.kind)).to eq(409)
    end

    it "matches its code, each group it sits in, and its kind" do
      expect(reason.matches?(:"proving_services.host.winter_march")).to be(true)
      expect(reason.matches?(:"proving_services.host")).to be(true)
      expect(reason.matches?(:proving_services)).to be(true)
      expect(reason.matches?(kind: :conflict)).to be(true)
    end

    it "matches no sibling code, other group or other kind" do
      expect(reason.matches?(:"proving_services.host.no_banners")).to be(false)
      expect(reason.matches?(:"proving_services.tithe")).to be(false)
      expect(reason.matches?(kind: :not_found)).to be(false)
    end

    it "does not match a group by a prefix that stops inside a name" do
      expect(reason.matches?(:"proving_services.host.winter_march")).to be(true)
      expect { reason.matches?(:"proving_services.ho") }.to raise_error(Servus::Codes::UnknownCodeError)
    end

    it "refuses a group in decline" do
      klass = service { def call = decline(:"proving_services.host") }

      expect { klass.call }.to raise_error(Servus::Codes::UnknownCodeError, /not a code in the code catalog/)
    end

    it "refuses a kind in decline, and says it is a kind" do
      klass = service { def call = decline(:conflict) }

      expect { klass.call }.to raise_error(Servus::Codes::UnknownCodeError, /It is a kind/)
    end

    it "refuses the short name of a code inside a group" do
      klass = service { def call = decline(:winter_march) }

      expect { klass.call }.to raise_error(Servus::Codes::UnknownCodeError)
    end

    it "takes a code given as a String" do
      klass = service { def call = decline("proving_services.host.winter_march") }

      expect(klass.call.reason.code).to eq(:"proving_services.host.winter_march")
    end
  end

  describe "data: and the catalog's data schema" do
    it "is on the reason, read by method" do
      reason = muster.call(house: stark, banners: []).reason

      expect(reason.data.house).to eq("Stark")
      expect(reason.to_h).to eq(
        code: :"proving_services.host.no_banners", kind: :unprocessable,
        message: "House Stark raised no banners", data: { house: "Stark" }
      )
    end

    it "fills the catalog's message" do
      expect(muster.call(house: stark, banners: %w[Umber], season: "autumn").reason.message)
        .to eq("House Stark musters 500 swords; a host needs 1000")
    end

    # LaySiege's `gold_dragons` defaults to 100, and no war chest was given.
    it "fills the message from data that includes a default argument" do
      reason = Proving::Services::LaySiege::Service.call(house: stark, castle: "Riverrun").reason

      expect(reason.code).to eq(:"proving_services.siege.no_war_chest")
      expect(reason.kind).to eq(:payment_required)
      expect(reason.message).to eq("A siege of Riverrun costs 100 dragons, and there is no war chest")
    end

    it "raises InvalidResultError for data that breaks the entry's schema" do
      klass = service { def call = decline(:"proving_services.roll_call.deserter", data: { house: 7 }) }

      expect { klass.call }
        .to raise_error(Servus::InvalidResultError, %r{Invalid data for decline proving_services.roll_call.deserter .*/house})
    end

    it "raises InvalidResultError for data the entry requires and the decline left out" do
      klass = service { def call = decline(:"proving_services.roll_call.deserter") }

      expect { klass.call }.to raise_error(Servus::InvalidResultError, /value at root is not an object/)
    end

    it "lets through data for an entry with no data schema" do
      klass = service { def call = decline(:"proving_services.host.winter_march", data: { snow: "deep" }) }

      expect(klass.call.reason.data.snow).to eq("deep")
    end
  end

  describe "the message" do
    it "is the catalog's, as written, for a decline with no data" do
      expect(muster.call(house: stark, season: "winter").reason.message).to eq("No host marches in winter")
    end

    it "is the one given with message:, in place of the catalog's" do
      create(:house, :rebellious, name: "Greyjoy")

      expect(claim.call(claimant: "Stark", rival: "Greyjoy").reason.message)
        .to eq("House Greyjoy rises in open rebellion against House Stark")
    end

    it "is not filled from the data when given with message:" do
      klass = service do
        def call = decline(:"proving_services.roll_call.deserter", message: "%{house} fled", data: { house: "Frey" })
      end

      expect(klass.call.reason.message).to eq("%{house} fled")
    end

    it "is the catalog's, filled from the data, when message: is not given" do
      create(:house, name: "Lannister")

      expect(claim.call(claimant: "Stark", rival: "Lannister").reason.message).to eq("House Stark's claim is contested")
    end

    it "is read from I18n for an entry with no message" do
      create(:house, :attainted, name: "Reyne")

      expect(claim.call(claimant: "Reyne").reason.message).to eq("House Reyne is attainted and may not claim the Iron Throne")
    end

    describe "in Spanish" do
      around { |example| I18n.with_locale(:es) { example.run } }

      it "is the Spanish translation of an I18n-only message" do
        create(:house, :attainted, name: "Reyne")

        expect(claim.call(claimant: "Reyne").reason.message)
          .to eq("La Casa Reyne está proscrita y no puede reclamar el Trono de Hierro")
      end

      it "is the Spanish translation over the catalog's English" do
        expect(muster.call(house: stark, banners: %w[Umber], season: "autumn").reason.message)
          .to eq("La Casa Stark reúne 500 espadas; una hueste necesita 1000")
      end

      it "is the catalog's English for a code with no Spanish" do
        expect(muster.call(house: stark, season: "winter").reason.message).to eq("No host marches in winter")
      end
    end

    # The message is worked out when it is read, so one reason reads in the
    # locale of whoever reads it.
    it "follows the locale of the reader, not of the call" do
      create(:house, :attainted, name: "Reyne")
      reason = claim.call(claimant: "Reyne").reason

      english = reason.message
      spanish = I18n.with_locale(:es) { reason.message }

      expect(english).to start_with("House Reyne")
      expect(spanish).to start_with("La Casa Reyne")
    end
  end

  describe "the result schema, with if/then/else" do
    it "lets through a crowned claimant with a ruler" do
      expect(claim.call(claimant: "Stark").data.to_h).to eq(crowned: true, ruler: "Stark")
    end

    it "lets through an uncrowned claimant with a reason" do
      create(:house, :neutral, name: "Tully")

      expect(claim.call(claimant: "Tully").data.reason).to eq("House Tully keeps to its lands")
    end

    it "requires a warning for a rebellious house, and allows none otherwise" do
      herald = Proving::Services::HeraldHouse::Service
      greyjoy = create(:house, :rebellious, name: "Greyjoy")

      expect(herald.call(id: greyjoy.id, name: "Greyjoy", standing: "rebellious").data.warning).to eq("Guards, watch the doors")
      expect(herald.call(id: stark.id, name: "Stark", standing: "loyal").data.to_h).not_to have_key(:warning)
    end

    it "raises InvalidResultError for a result that breaks the then branch" do
      klass = stub_const("ProvingSpec::Usurper", Class.new(claim) { def call = complete(crowned: true) })

      expect { klass.call(claimant: "Stark") }
        .to raise_error(Servus::InvalidResultError, /missing required properties: ruler/)
    end

    it "raises InvalidResultError for a result that breaks the else branch" do
      klass = stub_const("ProvingSpec::Silent", Class.new(claim) { def call = complete(crowned: false) })

      expect { klass.call(claimant: "Stark") }
        .to raise_error(Servus::InvalidResultError, /missing required properties: reason/)
    end
  end

  describe "the decline schema, with if/then" do
    def declining_with(code, data)
      stub_const("ProvingSpec::Claimant", Class.new(claim) { define_method(:call) { decline(code, data: data) } })
    end

    it "lets through a contested claim that names the rival" do
      expect(declining_with(:"proving_services.throne.claim_contested", { house: "Stark", rival: "Bolton" }).call(claimant: "Stark"))
        .to be_declined(:"proving_services.throne.claim_contested")
    end

    # The catalog asks only for `house`; the service's schema asks for more.
    it "refuses a contested claim the catalog allows but the service's schema does not" do
      expect { declining_with(:"proving_services.throne.claim_contested", { house: "Stark" }).call(claimant: "Stark") }
        .to raise_error(Servus::InvalidResultError, /Invalid decline proving_services.throne.claim_contested .*rival/)
    end

    it "asks nothing more of a code its if does not name" do
      expect(declining_with(:"proving_services.throne.claimant_attainted", { house: "Stark" }).call(claimant: "Stark"))
        .to be_declined(:"proving_services.throne.claimant_attainted")
    end

    it "refuses a code its enum does not list" do
      expect { declining_with(:"proving_services.host.winter_march", nil).call(claimant: "Stark") }
        .to raise_error(Servus::InvalidResultError, /Invalid decline proving_services.host.winter_march from ProvingSpec::Claimant/)
    end

    # record_not_found is listed: it is what ApplicationService's rescue_from
    # turns a missing claimant into.
    it "lets through a code a rescue_from declines with, when listed" do
      expect(claim.call(claimant: "Targaryen")).to be_declined(:record_not_found)
    end
  end
end
