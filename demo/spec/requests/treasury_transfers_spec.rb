# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# POST /treasury/transfers — Servus at the HTTP boundary
# =============================================================================
#
# Features exercised:
#   - call_service with on.complete and on.decline
#   - on.decline matching a code and a group, in the order written
#   - A decline the action handles, and declines ApiController answers
#   - rescue_from one kind's Servus::Error subclass
#   - Each kind mapping to its own HTTP status
#   - A custom kind and its status
#   - Invalid arguments answered with a 422
#   - The raise_service_error matcher
#
# -----------------------------------------------------------------------------
# What these specs are really asserting
# -----------------------------------------------------------------------------
#
# The action has two decline handlers: one for the code :insufficient_gold and
# one for the rest of the `treasury` group. Every other decline is answered by
# the one rescue_from in ApiController. In every case the status comes from
# the service layer, through the kind of the code it declined with.
#
# So this file is the proof that the split holds: change what a service declines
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

  describe "a completed transfer" do
    before { post_transfer(250) }

    it "responds 201" do
      expect(response).to have_http_status(:created)
    end

    # on.complete is given the data and renders it.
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

  describe "a decline the action handles" do
    # SufficientGoldGuard declines with treasury.insufficient_gold. The action's
    # on.decline(:"treasury.insufficient_gold") names it by its full code.
    before { post_transfer(99_999) }

    it "responds with the status the handler chose" do
      expect(response).to have_http_status(:unprocessable_content)
    end

    # reason.to_h: the code, the kind, the message and the data.
    it "renders the reason" do
      reason = response.parsed_body["reason"]

      expect(reason["code"]).to eq("treasury.insufficient_gold")
      expect(reason["kind"]).to eq("unprocessable")
      expect(reason["message"]).to eq("Vault holds 1000 dragons, needs 99999")
    end

    it "adds what only this handler knows" do
      expect(response.parsed_body["lender"]).to eq("Iron Bank of Braavos")
    end

    # treasury.insufficient_gold is in the `treasury` group as well, and the
    # action has a handler for that group. The handler written first wins.
    it "is not passed on to the group's handler" do
      expect(response.parsed_body).not_to have_key("appeal_to")
    end
  end

  describe "a decline the group's handler answers" do
    # TransferGold declines with treasury.house_rebellious, of kind forbidden,
    # for a rebellious house. The action has no handler for that code, but it
    # is in the `treasury` group, so on.decline(:treasury) answers it, with
    # the status the catalog gives its kind.
    before do
      from_house.update!(standing: "rebellious")
      post_transfer(10)
    end

    it "responds with the status of the decline's kind" do
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["reason"]).to include("code" => "treasury.house_rebellious", "kind" => "forbidden")
    end

    it "adds what the group's handler adds" do
      expect(response.parsed_body).to include("appeal_to" => "Master of Coin")
      expect(response.parsed_body).not_to have_key("lender")
    end
  end

  describe "a decline the action does not handle" do
    # record_not_found is not in the `treasury` group, and the action has no
    # handler for it, so call_service raises Servus::Error and ApiController
    # renders it.
    before do
      post "/treasury/transfers",
           params: { from_vault_id: from_vault.id, to_vault_id: 999_999, gold_dragons: 10 },
           as: :json
    end

    it "is answered by ApiController with the status of its kind" do
      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig("reason", "code")).to eq("record_not_found")
    end

    it "has none of the handlers' additions" do
      expect(response.parsed_body).not_to include("lender", "appeal_to")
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
      expect(response.parsed_body["reason"]).to include("code" => "record_not_found", "message" => "No such record")
    end
  end

  describe "a custom kind" do
    # treasury.house_attainted has the kind `attainted`, which this app's
    # catalog defines with the status 451. Nothing in a controller says 451:
    # the handler for the `treasury` group asks the catalog.
    before do
      from_house.update!(attainted: true)
      post_transfer(10)
    end

    it "responds with the status the catalog gives the kind" do
      expect(response).to have_http_status(451)
    end

    it "interpolates the decline's data into the message" do
      reason = response.parsed_body["reason"]

      expect(reason["message"]).to eq("House #{from_house.name} is attainted and may not move gold")
      expect(reason["data"]).to eq("name" => from_house.name)
    end

    # on.decline(:treasury) matches every code under that group.
    it "is handled by the group's handler" do
      expect(response.parsed_body["appeal_to"]).to eq("Master of Coin")
    end
  end

  describe "arguments that fail the schema" do
    # Invalid arguments are the client's mistake, not a business outcome: the
    # service raises Servus::InvalidArgumentsError rather than returning a
    # decline. Servus tells Rails that exception is a 422, so it is answered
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
# Without a block, call_service returns the data of a completed call and raises on a
# decline. The action reads top to bottom, and the second service runs only if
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

  it "sends no raven when the transfer declines" do
    expect { post_tribute(99_999) }.not_to change(Raven, :count)

    expect(response).to have_http_status(:unprocessable_content)
  end

  # Ravens::DispatchMessage ends with `error!`, which raises from inside the
  # service. What it raises is the Servus::Error subclass of the reason's
  # kind, here Servus::Error::Unavailable.
  describe "a service that raised with error!" do
    before { post_tribute(100, destination: "beyond_the_wall") }

    it "is answered with the status of its kind" do
      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body.dig("reason", "message")).to eq("No raven flies beyond the Wall")
    end

    # The controller rescues Servus::Error::Unavailable itself. That handler
    # is more specific than ApiController's, so it is the one that ran.
    it "is rescued by the handler for its kind's subclass" do
      expect(response.headers["Retry-After"]).to eq("3600")
    end
  end

  # A decline of any other kind is not an Unavailable, so it still goes to
  # ApiController.
  it "leaves other kinds to ApiController" do
    post_tribute(99_999)

    expect(response.headers).not_to have_key("Retry-After")
  end

  # raise_service_error asserts on the decline itself, for a spec that calls
  # the code a controller would without going through HTTP.
  it "raises a decline that names its code" do
    expect { raise Servus::Error.for(Ravens::DispatchMessage::Service.call(house_id: 999_999, message: "x")) }
      .to raise_service_error(:record_not_found)
  end
end
