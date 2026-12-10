# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# rescue_from Servus::Failure in a regular ActionController::Base controller
# =============================================================================
#
# Features exercised:
#   - rescue_from Servus::Failure, the general answer
#   - rescue_from a kind's subclass, declared later and so tried first
#   - rescue_from the subclass of a kind this app's catalog adds
#   - error! raised inside a service: on.failure never sees it, rescue_from does
#   - failure.status, failure.error and failure.message in a rescue_from block
#
# Every request goes to Proving::Http::RescuingController.
RSpec.describe "Proving::Http: rescue_from Servus::Failure", type: :request do
  include ProvingHttpHelpers

  def petition(verdict)
    post "/proving/http/rescuing/petitions", params: { petitioner: "Ser Davos", verdict: verdict }.compact, as: :json
  end

  it "answers a failure with the general handler, the status of its kind and the error" do
    petition("proving_http.petition.denied")

    expect(response).to have_http_status(:forbidden)
    expect(json).to eq("error" => { "code" => "proving_http.petition.denied", "kind" => "forbidden",
                                    "message" => "The Hand denies Ser Davos",
                                    "data" => { "petitioner" => "Ser Davos" } },
                       "rescued_as" => "failure")
  end

  it "answers a not_found failure with the handler for its kind's subclass" do
    petition("proving_http.kinds.not_found")

    expect(response).to have_http_status(:not_found)
    expect(response.media_type).to eq("text/plain")
    expect(response.body).to eq("Not found: proving_http.kinds.not_found: No such petition was ever made")
  end

  it "answers a failure of a kind the app adds with the handler for its subclass" do
    petition("proving_http.kinds.oath_broken")

    expect(response).to have_http_status(418)
    expect(json["rescued_as"]).to eq("oath_broken")
  end

  it "leaves the other custom kind to the general handler, with its own status" do
    petition("proving_http.kinds.sworn_silence")

    expect(response).to have_http_status(499)
    expect(json["rescued_as"]).to eq("failure")
  end

  it "has a Failure subclass for every kind, each a Servus::Failure" do
    Servus::Errors.catalog.kinds.names.each do |kind|
      klass = Servus::Failure.const_get(kind.to_s.camelize, false)

      expect(klass.superclass).to eq(Servus::Failure)
    end
  end

  it "renders the success when there is no failure" do
    petition(nil)

    expect(response).to have_http_status(:created)
    expect(json["granted"]["petitioner"]).to eq("Ser Davos")
  end

  # ---------------------------------------------------------------------------
  # error!
  # ---------------------------------------------------------------------------
  describe "a service that raises with error!" do
    before { get "/proving/http/rescuing/summons/Unknown" }

    it "never reaches the action's on.failure, even one naming its code" do
      expect(response.body).not_to include("handled_by")
    end

    it "is answered by rescue_from for its kind's subclass" do
      expect(response).to have_http_status(:not_found)
      expect(response.body).to eq("Not found: proving_http.raven.lost: The raven was lost over the Neck")
    end
  end

  it "renders the success of a service that could have raised" do
    get "/proving/http/rescuing/summons/Tully"

    expect(json).to eq("summons" => { "summoned" => "Tully" })
  end
end
