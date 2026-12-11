# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# GET /citadel/houses/:house_id — letting Rails do the rest
# =============================================================================
#
# Features exercised:
#   - call_service with no handlers
#   - @result in a view
#   - Unhandled declines answered by Rails with the status of their kind
#   - Servus::Error's subclasses, and its status, reason and response
#   - The raise_service_error matcher
#
# -----------------------------------------------------------------------------
# Who answers a decline nobody handled
# -----------------------------------------------------------------------------
#
# This controller has no handlers and no rescue_from. An unhandled decline is
# raised out of the action as a Servus::Error, and Rails deals with it like
# any exception it knows a status for.
#
# Rails only does that when it is showing exceptions, which this app's test
# environment does for the ones Rails can map to a status (`:rescuable`).
# The second half of this file turns that off to look at the exception itself.
RSpec.describe "GET /citadel/houses/:house_id" do
  let(:house) { create(:house, name: "Stark") }

  describe "a completed call" do
    before do
      create(:vault, house: house)
      get "/citadel/houses/#{house.id}"
    end

    # No on.complete, so Rails rendered show.html.erb as it would for any
    # action.
    it "renders the action's template" do
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/html")
    end

    # The view reads the data from @result, the Response call_service kept.
    it "gives the view the response in @result" do
      expect(response.body).to include("<h1>Stark</h1>")
      expect(response.body).to include("loyal")
    end
  end

  describe "declines, as Rails answers them" do
    # Servus registers every kind's status with Rails at boot. No controller
    # code is involved in either of these.
    it "answers a not_found decline with a 404" do
      get "/citadel/houses/999999"

      expect(response).to have_http_status(:not_found)
    end

    it "answers a conflict decline with a 409" do
      create(:vault, house: house, sealed: true)

      get "/citadel/houses/#{house.id}"

      expect(response).to have_http_status(:conflict)
    end
  end

  describe "declines, as exceptions" do
    # With show_exceptions off, Rails lets the exception out of the request,
    # which is how a spec gets to look at it.
    around do |example|
      shown = Rails.application.env_config["action_dispatch.show_exceptions"]
      Rails.application.env_config["action_dispatch.show_exceptions"] = :none
      example.run
    ensure
      Rails.application.env_config["action_dispatch.show_exceptions"] = shown
    end

    before { create(:vault, house: house, sealed: true) }

    # raise_service_error takes what be_declined takes: a full code,
    # a group, or a kind as a keyword.
    it "raises a decline that matches its code" do
      expect { get "/citadel/houses/#{house.id}" }.to raise_service_error(:"citadel.vault_sealed")
    end

    it "raises a decline that matches its group and its kind" do
      expect { get "/citadel/houses/#{house.id}" }.to raise_service_error(:citadel)
      expect { get "/citadel/houses/#{house.id}" }.to raise_service_error(kind: :conflict)
    end

    # With no argument it asks only that a service decline was raised.
    it "raises a decline, whatever it is" do
      expect { get "/citadel/houses/999999" }.to raise_service_error
    end

    it "does not match a decline of another kind" do
      expect { get "/citadel/houses/999999" }.not_to raise_service_error(kind: :conflict)
    end

    # Each kind has its own subclass, so `rescue` and rescue_from can name one
    # kind. The exception carries the declined response it was raised for.
    it "raises the subclass of the reason's kind, carrying the response" do
      expect { get "/citadel/houses/#{house.id}" }.to raise_error(Servus::Error::Conflict) do |error|
        expect(error).to be_a(Servus::Error)
        expect(error.status).to eq(409)
        expect(error.reason.code).to eq(:"citadel.vault_sealed")
        expect(error.response).to be_declined(:"citadel.vault_sealed")
      end
    end

    it "raises a different subclass for a different kind" do
      expect { get "/citadel/houses/999999" }.to raise_error(Servus::Error::NotFound)
    end
  end
end
