# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Strong params into an arguments schema
# =============================================================================
#
# Features exercised:
#   - call_service given permitted ActionController::Parameters, with an
#     array and a nested object among them
#   - Strong params choosing the keys, the schema checking the values
#   - JSON keeps types; a form sends Strings, which an integer refuses
#   - A JSON null for an optional argument
#   - wrap_parameters: a JSON body with no root key still reaches
#     params.require(:petition)
#   - params.require with no root at all: a 400 before any service runs
#   - Controller bugs: permitting a key the schema does not list, and passing
#     params that were never permitted
#
# Every request goes to Proving::Http::PetitionsController.
RSpec.describe "Proving::Http: strong params and the arguments schema", type: :request do
  include ProvingHttpHelpers

  let(:petition) do
    { petitioner: "Ser Davos", plea: "mercy for my son", gold: 3,
      witnesses: %w[Stannis Melisandre], seal: { house: "Baratheon" } }
  end

  def create(body, format = :json)
    post "/proving/http/petitions", params: body, as: format
  end

  describe "a JSON body" do
    it "reaches the service with every permitted value and its type" do
      create({ petition: petition })

      expect(response).to have_http_status(:created)
      expect(json["petition"]).to include(
        "petitioner" => "Ser Davos", "plea" => "mercy for my son", "gold" => 3,
        "witnesses" => %w[Stannis Melisandre], "seal" => { "house" => "Baratheon" }
      )
    end

    it "gives an argument left out its schema default" do
      create({ petition: { petitioner: "Ser Davos" } })

      expect(json["petition"]).to include("plea" => "justice", "gold" => nil, "witnesses" => nil)
    end

    it "drops a key strong params did not permit before the schema sees it" do
      create({ petition: petition.merge(bribe: "a chest of gold") })

      expect(response).to have_http_status(:created)
      expect(json["petition"]).not_to have_key("bribe")
    end

    # seal: [:house] permits only `house`, so a key the schema would refuse
    # never gets there: strong params dropped it first.
    it "drops an unpermitted key inside a permitted object" do
      create({ petition: petition.merge(seal: { house: "Baratheon", forged: true }) })

      expect(response).to have_http_status(:created)
      expect(json["petition"]["seal"]).to eq("house" => "Baratheon")
    end

    it "refuses a nested object the schema refuses, with a 422" do
      create({ petition: petition.merge(seal: { house: 7 }) })

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "refuses a value of the wrong type with a 422" do
      create({ petition: petition.merge(gold: -1) })

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "refuses an empty petitioner, which minLength forbids" do
      create({ petition: petition.merge(petitioner: "") })

      expect(response).to have_http_status(:unprocessable_content)
    end

    # Permitted, then given to the service as nil: the schema's "integer"
    # does not allow null. A client that sends null for "not given" needs
    # the schema to say ["integer", "null"], or the controller to compact.
    it "refuses a JSON null for an optional argument whose type is not nullable" do
      create({ petition: petition.merge(gold: nil) })

      expect(response).to have_http_status(:unprocessable_content)
    end

    # An array of scalars is permitted with `witnesses: []`, which drops an
    # array of objects altogether, so the service never sees it.
    it "drops an array of objects where an array of strings is permitted" do
      create({ petition: petition.merge(witnesses: [{ name: "Stannis" }]) })

      expect(response).to have_http_status(:created)
      expect(json["petition"]["witnesses"]).to be_nil
    end

    # ActionController::API wraps a JSON body in a key named for the
    # controller, so params.require(:petition) finds it.
    it "is wrapped by wrap_parameters when it has no root key" do
      create(petition)

      expect(response).to have_http_status(:created)
      expect(json["petition"]["petitioner"]).to eq("Ser Davos")
    end
  end

  describe "a form" do
    it "reaches the service as Strings, which the integer in the schema refuses" do
      create({ petition: petition }, nil)

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "passes when every value it sends is a String the schema allows" do
      create({ petition: { petitioner: "Ser Davos", witnesses: %w[Stannis] } }, nil)

      expect(response).to have_http_status(:created)
      expect(json["petition"]["witnesses"]).to eq(%w[Stannis])
    end

    # A form is not wrapped, so the root is missing.
    it "is a 400 with no root key, and no service is called" do
      calls = notifications("call.servus") { create({ petitioner: "Ser Davos" }, nil) }

      expect(response).to have_http_status(:bad_request)
      expect(calls).to be_empty
    end
  end

  # ---------------------------------------------------------------------------
  # Controller bugs
  # ---------------------------------------------------------------------------
  describe "a controller that gets its params wrong" do
    around { |example| with_exceptions_raised(&example) }

    # The schema is the service's list of arguments, so an extra key is a
    # caller bug: ArgumentError, a 500, and not the client's 422.
    it "raises ArgumentError for a permitted key the schema does not list" do
      expect { post "/proving/http/petitions/bribed", params: { petition: petition.merge(bribe: "gold") }, as: :json }
        .to raise_error(ArgumentError, "unknown keyword: :bribe")
    end

    it "raises ActionController::UnfilteredParameters for params that were never permitted" do
      expect { post "/proving/http/petitions/unpermitted", params: { petition: petition }, as: :json }
        .to raise_error(ActionController::UnfilteredParameters)
    end
  end
end
