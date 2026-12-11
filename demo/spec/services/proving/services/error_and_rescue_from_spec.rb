# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# error! and rescue_from
# =============================================================================
#
# Features exercised:
#   - `error!`: raises Servus::Error of its kind's subclass, carrying the
#     declined response; `message:`; no `data:`; a code whose message needs data
#   - `rescue_from` with `use:` a code, and with a block (`decline`, `success`,
#     a guard, or nothing a response is made of)
#   - The exception kept as `error.cause`
#   - What `rescue_from` does not catch, even `rescue_from StandardError`:
#     invalid arguments, an invalid result, invalid decline data, a
#     handwritten initialize
#   - Which declaration answers when more than one covers the exception
#
# Subject: Proving::Services::HeraldHouse::Service, whose catch-all
# `rescue_from StandardError` is the kind a base class is tempted to write.
RSpec.describe "Proving::Services: error! and rescue_from" do
  let!(:stark) { create(:house, name: "Stark") }
  let(:herald) { Proving::Services::HeraldHouse::Service }

  def service(parent = ApplicationService, &body)
    stub_const("ProvingSpec::Rescue#{SecureRandom.hex(4).upcase}", Class.new(parent, &body))
  end

  describe "error!" do
    subject(:collect) { Proving::Services::PayTithe::Service.call(vault: vault, crown_vault: crown, tithe: 50) }

    let(:vault) { create(:vault, house: stark, gold_dragons: 100) }
    let(:crown) { create(:vault, :sealed) }

    it "raises Servus::Error, of the subclass for its kind" do
      expect { collect }.to raise_error(Servus::Error::Internal)
    end

    it "carries the declined response, its reason, and the kind's status" do
      expect { collect }.to raise_error(Servus::Error) do |failure|
        expect(failure.response).to be_declined(:"proving_services.tithe.crown_vault_sealed")
        expect(failure.reason.kind).to eq(:internal)
        expect(failure.status).to eq(500)
        expect(failure.reason.data).to be_nil
        expect(failure.message).to eq("proving_services.tithe.crown_vault_sealed: The crown's vault is sealed; the tithe was not taken")
      end
    end

    it "can be rescued as Servus::Error, or by its kind" do
      expect { collect }.to raise_error(Servus::Error)
      expect { collect }.to raise_error(an_instance_of(Servus::Error::Internal))
    end

    it "takes message: in place of the catalog's" do
      klass = service { def call = error!(:"proving_services.tithe.crown_vault_sealed", message: "The Hand sealed it") }

      expect { klass.call }.to raise_error(Servus::Error, "proving_services.tithe.crown_vault_sealed: The Hand sealed it")
    end

    it "takes no data:" do
      klass = service { def call = error!(:"proving_services.tithe.crown_vault_sealed", data: { house: "Stark" }) }

      expect { klass.call }.to raise_error(ArgumentError, "unknown keyword: :data")
    end

    it "refuses a code that is not in the catalog" do
      klass = service { def call = error!(:crown_vault_sealed) }

      expect { klass.call }.to raise_error(Servus::Codes::UnknownCodeError)
    end

    # error! has no data to fill a message with. A code whose message has a
    # placeholder needs message: (as the docs say), or it raises I18n's error.
    it "raises I18n's error for a code whose message needs data, without message:" do
      klass = service { def call = error!(:"proving_services.roll_call.deserter") }

      expect { klass.call }.to raise_error(I18n::MissingInterpolationArgument, /house/)
    end

    it "works for such a code with message:" do
      klass = service { def call = error!(:"proving_services.roll_call.deserter", message: "A house fled") }

      expect { klass.call }.to raise_error(Servus::Error::Conflict, /A house fled/)
    end

    it "ends the service where it is raised" do
      log = []
      klass = service do
        define_method(:call) do
          log << :before
          error!(:"proving_services.tithe.crown_vault_sealed")
          log << :after
        end
      end

      expect { klass.call }.to raise_error(Servus::Error)
      expect(log).to eq([:before])
    end

    # HeraldHouse calls error! for a herald whose house does not match the
    # id. Its catch-all rescue_from StandardError then sees Servus::Error.
    it "is not normalized away by a catch-all rescue_from" do
      expect { herald.call(id: stark.id, name: "Lannister", standing: "loyal") }
        .to raise_error(Servus::Error::Internal)
    end
  end

  describe "rescue_from with use: a code" do
    it "declines with the code, the kind and message of its entry, keeping the cause" do
      result = Proving::Services::MusterHost::Service.call(house: 0, banners: %w[Umber])

      expect(result).to be_declined(:record_not_found)
      expect(result.reason.kind).to eq(:not_found)
      expect(result.reason.message).to eq("No such record")
      expect(result.reason.cause).to be_a(ActiveRecord::RecordNotFound)
      expect(result.reason.cause.message).to include("House")
    end

    it "does not put the exception's text in the message" do
      result = Proving::Services::MusterHost::Service.call(house: 0, banners: %w[Umber])

      expect(result.reason.message).not_to include("Couldn't find")
      expect(result.reason.to_h).not_to have_key(:cause)
    end

    it "covers a subclass of the exception it names" do
      klass = service do
        rescue_from IndexError, use: :upstream_timeout
        def call = {}.fetch(:raven) # KeyError < IndexError
      end

      expect(klass.call).to be_declined(:upstream_timeout)
    end

    it "checks the code only when the exception is rescued" do
      klass = service do
        rescue_from KeyError, use: :not_a_code
        def call = complete(ok: true)
      end

      expect(klass.call).to be_completed
      expect { service(klass) { def call = {}.fetch(:x) }.call }.to raise_error(Servus::Codes::UnknownCodeError)
    end
  end

  describe "rescue_from with a block" do
    it "declines with what the block's decline gives, the data checked, the cause kept" do
      hoarse = stub_const("ProvingSpec::Hoarse", Class.new(herald) { def call = raise(IOError, "hoarse") })

      result = hoarse.call(id: stark.id, name: "Stark", standing: "loyal")

      expect(result).to be_declined(:"proving_services.herald.voice_lost")
      expect(result.reason.data.exception).to eq("IOError")
      expect(result.reason.cause).to be_a(IOError)
      expect(result.reason.message).to eq("The herald lost his voice")
    end

    it "recovers with a completed call the block returns" do
      klass = service do
        rescue_from(KeyError) { |exception| complete(recovered: exception.key.to_s) }
        def call = {}.fetch(:raven)
      end

      expect(klass.call.data.recovered).to eq("raven")
    end

    it "lets the exception through when the block returns no response" do
      klass = service do
        rescue_from(KeyError) { |_exception| "shrugged" }
        def call = {}.fetch(:raven)
      end

      expect { klass.call }.to raise_error(KeyError)
    end

    it "raises what the block raises" do
      klass = service do
        rescue_from(KeyError) { |_exception| raise ArgumentError, "worse" }
        def call = {}.fetch(:raven)
      end

      expect { klass.call }.to raise_error(ArgumentError, "worse")
    end

    it "ends with a guard's decline, given the cause" do
      klass = service do
        rescue_from(KeyError) { |_exception| LoyalHouseGuard.enforce!(house: House.create!(name: "Bolton", standing: "rebellious")) }
        def call = {}.fetch(:raven)
      end

      result = klass.call

      expect(result).to be_declined(:disloyal_house)
      expect(result.reason.cause).to be_a(KeyError)
    end

    it "checks the block's decline data against the catalog" do
      klass = service do
        rescue_from(KeyError) { |_exception| decline(:"proving_services.herald.voice_lost", data: { exception: 1 }) }
        def call = {}.fetch(:raven)
      end

      expect { klass.call }.to raise_error(Servus::InvalidResultError)
    end

    # The block runs apart from the service: it has `success` and
    # `decline`, not the service's arguments or methods.
    it "cannot read the service's arguments" do
      klass = service do
        schema arguments: { type: "object", properties: { house: {} } }
        rescue_from(KeyError) { |_exception| decline(:record_not_found, message: "No raven for #{house}") }
        def call = {}.fetch(:raven)
      end

      expect { klass.call(house: "Stark") }.to raise_error(NameError, /undefined local variable or method .house./)
    end
  end

  describe "what rescue_from StandardError does not catch" do
    it "invalid arguments" do
      expect { herald.call(id: stark.id, name: "Stark") }.to raise_error(Servus::InvalidArgumentsError)
    end

    it "an argument the schema does not list" do
      expect { herald.call(id: stark.id, name: "Stark", standing: "loyal", sigil: "wolf") }.to raise_error(ArgumentError)
    end

    it "a result that breaks the result schema" do
      klass = stub_const("ProvingSpec::Mute", Class.new(herald) { def call = complete(announcement: "Stark", standing: "rebellious") })

      expect { klass.call(id: stark.id, name: "Stark", standing: "loyal") }.to raise_error(Servus::InvalidResultError)
    end

    it "decline data that breaks the catalog entry" do
      klass = stub_const("ProvingSpec::Garbled", Class.new(herald) { def call = decline(:"proving_services.herald.voice_lost", data: {}) })

      expect { klass.call(id: stark.id, name: "Stark", standing: "loyal") }.to raise_error(Servus::InvalidResultError)
    end

    it "a handwritten initialize" do
      klass = stub_const("ProvingSpec::Initialized", Class.new(herald) { def initialize(**) = nil })

      expect { klass.call(id: stark.id, name: "Stark", standing: "loyal") }.to raise_error(Servus::InitializerDefinedError)
    end

    # A called service's invalid arguments are raised inside this service's
    # `call`, and still pass through: Servus's own errors are never rescued.
    it "a called service's validation error, raised inside call" do
      klass = stub_const("ProvingSpec::Relay", Class.new(herald) do
        def call = Proving::Services::MusterHost::Service.call(banners: [])
      end)

      expect { klass.call(id: stark.id, name: "Stark", standing: "loyal") }.to raise_error(Servus::InvalidArgumentsError)
    end
  end

  describe "more than one declaration that covers the exception" do
    it "answers with a subclass's catch-all, declared last, over ApplicationService's own" do
      klass = stub_const("ProvingSpec::Lost", Class.new(herald) { def call = House.find(0) })

      expect(klass.call(id: stark.id, name: "Stark", standing: "loyal")).to be_declined(:"proving_services.herald.voice_lost")
    end

    # ActiveSupport::Rescuable, and so Rails controllers and jobs, try the
    # handler declared last first, so a subclass can be more specific than
    # its parent.
    it "lets a subclass's specific declaration win over its parent's broad one" do
      parent = service { rescue_from StandardError, use: :upstream_timeout }
      child  = service(parent) do
        rescue_from KeyError, use: :record_not_found
        def call = {}.fetch(:raven)
      end

      expect(child.call).to be_declined(:record_not_found)
    end

    it "uses the last that covers it within one class too" do
      klass = service do
        rescue_from StandardError, use: :upstream_timeout
        rescue_from KeyError, use: :record_not_found
        def call = {}.fetch(:raven)
      end

      expect(klass.call).to be_declined(:record_not_found)
    end
  end
end
