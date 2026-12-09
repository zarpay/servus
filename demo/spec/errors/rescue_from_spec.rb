# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# rescue_from — exceptions becoming failures
# =============================================================================
#
# Features exercised:
#   - `use:` with a catalog code
#   - `use:` with a code of another kind, and a kind refused in its place
#   - The block form, passing `message:` and `data:`
#   - error.cause
#   - An exception no declaration covers
#   - Declarations inherited from ApplicationService
#
# Every declaration here is made once, in app/services/application_service.rb.
# The services below inherit them and do nothing but raise.
RSpec.describe "rescue_from" do
  def service_that_raises(name, &raiser)
    stub_const(name, Class.new(ApplicationService) do
      schema arguments: { type: "object" }

      define_method(:call, &raiser)
    end)
  end

  describe "use: with a code" do
    subject(:result) { Citadel::ConsultRecords::Service.call(house_id: 999_999) }

    it "fails with the code, and the kind and message of its entry" do
      expect(result).to be_service_failure(:record_not_found).with_message("No such record")
      expect(result.error.kind).to eq(:not_found)
    end

    it "keeps the exception on the error" do
      expect(result.error.cause).to be_a(ActiveRecord::RecordNotFound)
      expect(result.error.cause.message).to include("Couldn't find House")
    end
  end

  describe "use: with a code of another kind" do
    subject(:result) do
      service_that_raises("Ravens::Lost::Service") { raise Timeout::Error, "no word from the Wall" }.call
    end

    # ApplicationService maps Timeout::Error to upstream_timeout, whose kind
    # is timeout. The exception's own text is on the cause, not in the
    # message.
    it "fails with the code, of its entry's kind" do
      expect(result).to be_service_failure(:upstream_timeout).with_message("The upstream did not answer in time")
      expect(result).to be_service_failure(kind: :timeout)
      expect(result.error.entry).to be_present
    end

    # `use:` names a catalog code. A kind in its place raises when the
    # exception is rescued.
    it "refuses a kind in the code's place" do
      kindly = stub_const("Ravens::Kindly::Service", Class.new(Servus::Base) do
        schema arguments: { type: "object" }
        rescue_from Timeout::Error, use: :timeout

        def call = raise(Timeout::Error)
      end)

      expect { kindly.call }.to raise_error(Servus::Errors::UnknownCodeError, /:timeout is not a code.*It is a kind/)
    end

    it "keeps the exception on the error" do
      expect(result.error.cause).to be_a(Timeout::Error)
      expect(result.error.cause.message).to eq("no word from the Wall")
    end

    # shared.yml gives `timeout` the status 504 in place of the default 408.
    it "is answered with the status this app gives the kind" do
      expect(Servus::Failure.for(result).status).to eq(504)
    end
  end

  describe "the block form" do
    subject(:result) do
      service_that_raises("Citadel::Careless::Service") { House.create!(name: nil, standing: "feral") }.call
    end

    # The block passed `message:`, which wins over the catalog's
    # "The record was invalid".
    it "fails with what the block returned" do
      expect(result).to be_service_failure(:record_invalid)
      expect(result.error.message).to eq("Name can't be blank and Standing is not included in the list")
    end

    # And `data:`, which record_invalid's entry declares as a list of strings.
    it "carries the data the block gave it" do
      expect(result.error.data.errors).to eq(["Name can't be blank", "Standing is not included in the list"])
    end

    # `failure` in the block is given the exception as the cause without
    # being asked.
    it "keeps the exception on the error" do
      expect(result.error.cause).to be_a(ActiveRecord::RecordInvalid)
    end
  end

  describe "an exception nothing declares" do
    # rescue_from is a list of the exceptions that are outcomes. Anything
    # else is a bug, and it is raised.
    it "is raised" do
      broken = service_that_raises("Citadel::Broken::Service") { raise ArgumentError, "a bug" }

      expect { broken.call }.to raise_error(ArgumentError, "a bug")
    end
  end

  describe "inheritance" do
    it "gives every service the declarations of ApplicationService" do
      rescued = Treasury::TransferGold::Service.rescuable_configs.flat_map(&:exceptions)

      expect(rescued).to include(ActiveRecord::RecordNotFound, Timeout::Error, ActiveRecord::RecordInvalid)
    end

    # A subclass adds to the list. The first declaration that covers the
    # exception is used, so the base class's come first.
    it "lets a service add its own" do
      fussy = stub_const("Ravens::Fussy::Service", Class.new(ApplicationService) do
        schema arguments: { type: "object" }
        rescue_from ZeroDivisionError, use: :unavailable

        def call = 1 / 0
      end)

      expect(ApplicationService.rescuable_configs.size).to eq(3)
      expect(fussy.rescuable_configs.size).to eq(4)
    end
  end
end
