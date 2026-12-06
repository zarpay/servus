# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# POST /treasury/transfers — Servus at the HTTP boundary
# =============================================================================
#
# Features exercised:
#   - call_service with on.success and on.failure
#   - A failure the action handles, and failures ApiController answers
#   - Each kind mapping to its own HTTP status
#   - A custom kind and its status
#   - Invalid arguments answered with a 422
#   - The raise_service_failure matcher
#
# -----------------------------------------------------------------------------
# What these specs are really asserting
# -----------------------------------------------------------------------------
#
# The action has one failure handler, for :insufficient_gold. Every other
# status below is decided by the service layer, through the kind of the code
# it failed with, and answered by the one rescue_from in ApiController.
#
# So this file is the proof that the split holds: change what a service fails
# with and the HTTP response follows, without touching the controller.
RSpec.describe "POST /treasury/transfers" do
  let(:from_house) { create(:house) }
  let(:from_vault) { create(:vault, house: from_house, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault, gold_dragons: 0) }

  def post_transfer(amount, from: from_vault, to: to_vault)
    post "/treasury/transfers",
         params: { from_vault_id: from.id, to_vault_id: to.id, gold_dragons: amount },
         as: :json
  end

  describe "a successful transfer" do
    before { post_transfer(250) }

    it "responds 201" do
      expect(response).to have_http_status(:created)
    end

    # on.success is given the data and renders it.
    it "returns the service's result data" do
      body = response.parsed_body

      expect(body.dig("transfer", "transferred")).to eq(250)
      expect(body.dig("transfer", "from_balance")).to eq(750)
      expect(body.dig("transfer", "to_balance")).to eq(250)
    end

    it "actually moved the gold" do
      expect(from_vault.reload.gold_dragons).to eq(750)
    end
  end

  describe "a failure the action handles" do
    # SufficientGoldGuard fails with treasury.insufficient_gold. The action's
    # on.failure(:insufficient_gold) names it without its group.
    before { post_transfer(99_999) }

    it "responds with the status the handler chose" do
      expect(response).to have_http_status(:unprocessable_content)
    end

    # error.to_h: the code, the kind, the message and the data.
    it "renders the error" do
      error = response.parsed_body["error"]

      expect(error["code"]).to eq("treasury.insufficient_gold")
      expect(error["kind"]).to eq("unprocessable")
      expect(error["message"]).to eq("Vault holds 1000 dragons, needs 99999")
    end

    it "adds what only this handler knows" do
      expect(response.parsed_body["lender"]).to eq("Iron Bank of Braavos")
    end
  end

  describe "a failure the action does not handle" do
    # StateGuard is one of Servus's own, and fails with servus.guards.state.
    # The action has no handler for it, so call_service raises Servus::Failure
    # and ApiController renders it.
    before do
      from_house.update!(standing: "rebellious")
      post_transfer(10)
    end

    it "is answered by ApiController with the status of its kind" do
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body.dig("error", "code")).to eq("servus.guards.state")
    end

    it "has none of the handler's additions" do
      expect(response.parsed_body).not_to have_key("lender")
    end
  end

  describe "a record that is not there" do
    # ApplicationService's rescue_from turns RecordNotFound into the code
    # :record_not_found, whose kind is not_found.
    before do
      post "/treasury/transfers",
           params: { from_vault_id: 999_999, to_vault_id: to_vault.id, gold_dragons: 1 },
           as: :json
    end

    it "responds 404 rather than 500" do
      expect(response).to have_http_status(:not_found)
    end

    it "renders the code and the catalog's message" do
      expect(response.parsed_body["error"]).to include("code" => "record_not_found", "message" => "No such record")
    end
  end

  describe "a custom kind" do
    # treasury.house_attainted has the kind `attainted`, which this app's
    # catalog defines with the status 451. Nothing in a controller says 451.
    before do
      from_house.update!(attainted: true)
      post_transfer(10)
    end

    it "responds with the status the catalog gives the kind" do
      expect(response).to have_http_status(451)
    end

    it "interpolates the failure's data into the message" do
      error = response.parsed_body["error"]

      expect(error["message"]).to eq("House #{from_house.name} is attainted and may not move gold")
      expect(error["data"]).to eq("name" => from_house.name)
    end
  end

  describe "arguments that fail the schema" do
    # Invalid arguments are the client's mistake, not a business outcome: the
    # service raises Servus::InvalidArgumentsError rather than returning a
    # failure. Servus tells Rails that exception is a 422, so it is answered
    # like ActiveRecord::RecordNotFound is answered with a 404.
    it "responds 422" do
      post_transfer(0)

      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end

# =============================================================================
# POST /treasury/tributes — two services in one action
# =============================================================================
#
# Without a block, call_service returns the data of a success and raises on a
# failure. The action reads top to bottom, and the second service runs only if
# the first worked.
RSpec.describe "POST /treasury/tributes" do
  let(:house) { create(:house) }
  let(:from_vault) { create(:vault, house: house, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault, gold_dragons: 0) }

  def post_tribute(amount, **extra)
    post "/treasury/tributes",
         params: { from_vault_id: from_vault.id, to_vault_id: to_vault.id,
                   gold_dragons: amount, house_id: house.id, **extra },
         as: :json
  end

  it "moves the gold, then sends the raven" do
    expect { post_tribute(100) }.to change(Raven, :count).by(1)

    expect(response).to have_http_status(:created)
    expect(response.parsed_body.dig("transfer", "transferred")).to eq(100)
    expect(Raven.last.message).to eq("A tribute of 100 dragons is paid")
  end

  it "sends no raven when the transfer fails" do
    expect { post_tribute(99_999) }.not_to change(Raven, :count)

    expect(response).to have_http_status(:unprocessable_content)
  end

  # Ravens::DispatchMessage ends with `error!`, which raises Servus::Failure
  # from inside the service. It reaches ApiController the same way.
  it "answers a service that raised with error!" do
    post_tribute(100, destination: "beyond_the_wall")

    expect(response).to have_http_status(:service_unavailable)
    expect(response.parsed_body.dig("error", "message")).to eq("No raven can reach beyond_the_wall")
  end

  # raise_service_failure asserts on the failure itself, for a spec that calls
  # the code a controller would without going through HTTP.
  it "raises a failure that names its code" do
    expect { raise Servus::Failure.for(Ravens::DispatchMessage::Service.call(house_id: 999_999, message: "x")) }
      .to raise_service_failure(:record_not_found)
  end
end
