# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# GET /citadel/houses/:house_id — letting Rails do the rest
# =============================================================================
#
# Features exercised:
#   - call_service with no handlers
#   - @result in a view
#   - Unhandled failures answered by Rails with the status of their kind
#   - Servus::Failure's subclasses, and its status, error and response
#   - The raise_service_failure matcher
#
# -----------------------------------------------------------------------------
# Who answers a failure nobody handled
# -----------------------------------------------------------------------------
#
# This controller has no handlers and no rescue_from. An unhandled failure is
# raised out of the action as a Servus::Failure, and Rails deals with it like
# any exception it knows a status for.
#
# Rails only does that when it is showing exceptions, which this app's test
# environment does for the ones Rails can map to a status (`:rescuable`).
# The second half of this file turns that off to look at the exception itself.
RSpec.describe "GET /citadel/houses/:house_id" do
  let(:house) { create(:house, name: "Stark") }

  describe "a success" do
    before do
      create(:vault, house: house)
      get "/citadel/houses/#{house.id}"
    end

    # No on.success, so Rails rendered show.html.erb as it would for any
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

  describe "failures, as Rails answers them" do
    # Servus registers every kind's status with Rails at boot. No controller
    # code is involved in either of these.
    it "answers a not_found failure with a 404" do
      get "/citadel/houses/999999"

      expect(response).to have_http_status(:not_found)
    end

    it "answers a conflict failure with a 409" do
      create(:vault, house: house, sealed: true)

      get "/citadel/houses/#{house.id}"

      expect(response).to have_http_status(:conflict)
    end
  end

  describe "failures, as exceptions" do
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

    # raise_service_failure takes what be_service_failure takes: a code, with
    # or without its group, a group, or a kind.
    it "raises a failure that matches its code" do
      expect { get "/citadel/houses/#{house.id}" }.to raise_service_failure(:"citadel.vault_sealed")
      expect { get "/citadel/houses/#{house.id}" }.to raise_service_failure(:vault_sealed)
    end

    it "raises a failure that matches its group and its kind" do
      expect { get "/citadel/houses/#{house.id}" }.to raise_service_failure(:citadel)
      expect { get "/citadel/houses/#{house.id}" }.to raise_service_failure(:conflict)
    end

    # With no argument it asks only that a service failure was raised.
    it "raises a failure, whatever it is" do
      expect { get "/citadel/houses/999999" }.to raise_service_failure
    end

    it "does not match a failure of another kind" do
      expect { get "/citadel/houses/999999" }.not_to raise_service_failure(:conflict)
    end

    # Each kind has its own subclass, so `rescue` and rescue_from can name one
    # kind. The exception carries the failed response it was raised for.
    it "raises the subclass of the error's kind, carrying the response" do
      expect { get "/citadel/houses/#{house.id}" }.to raise_error(Servus::Failure::Conflict) do |failure|
        expect(failure).to be_a(Servus::Failure)
        expect(failure.status).to eq(409)
        expect(failure.error.code).to eq(:"citadel.vault_sealed")
        expect(failure.response).to be_service_failure(:vault_sealed)
      end
    end

    it "raises a different subclass for a different kind" do
      expect { get "/citadel/houses/999999" }.to raise_error(Servus::Failure::NotFound)
    end
  end
end
