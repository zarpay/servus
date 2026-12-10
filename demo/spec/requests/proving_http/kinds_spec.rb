# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Every kind's HTTP status, end to end
# =============================================================================
#
# Features exercised:
#   - Each kind in the catalog (the 20 defaults, the two this app changes or
#     adds in shared.yml, and the two proving_http.yml adds) answered with
#     its status, through a real route
#   - An ActionController::API controller with rescue_from Servus::Failure:
#     the JSON envelope the client sees
#   - An ActionController::Base controller with no rescue_from: Rails answers
#     from rescue_responses, with the debug page locally and the public page
#     (or a small JSON body) in production
#   - The catalog's description never reaches the client
#   - error! raised by a service, through call_service
RSpec.describe "Proving::Http: every kind's status", type: :request do
  include ProvingHttpHelpers

  # Every kind proving_http.yml has a code for: proving_http.kinds.<kind>.
  # The examples are generated from the catalog, so a kind given a code there
  # later is covered without editing this file.
  kinds = Servus::Errors.catalog.kinds.to_h.select do |kind, _status|
    Servus::Errors.catalog[:"proving_http.kinds.#{kind}"]
  end

  it "has a proving_http.kinds code for every default kind and every kind this app adds" do
    expected = Servus::Errors::Kinds::DEFAULTS.keys + %i[attainted oath_broken sworn_silence]

    expect(kinds.keys).to match_array(expected)
  end

  it "covers the defaults, this app's custom kinds and its changed status" do
    expect(kinds).to include(oath_broken: 418, sworn_silence: 499, attainted: 451, timeout: 504)
  end

  describe "an API controller with rescue_from Servus::Failure" do
    kinds.each do |kind, status|
      it "answers a #{kind} failure with #{status} and the error as JSON" do
        get "/proving/http/kinds/#{kind}"

        expect(response).to have_http_status(status)
        expect(response.media_type).to eq("application/json")
        expect(json).to eq(
          "error" => {
            "code" => "proving_http.kinds.#{kind}",
            "kind" => kind.to_s,
            "message" => Servus::Errors.catalog[:"proving_http.kinds.#{kind}"].message,
            "data" => { "petitioner" => "Ser Davos" }
          }
        )
      end
    end

    it "never shows the catalog's description" do
      kinds.each_key do |kind|
        get "/proving/http/kinds/#{kind}"

        expect(response.body).not_to include("SECRET")
      end
    end

    it "answers with exactly code, kind, message and data" do
      get "/proving/http/kinds/conflict"

      expect(json["error"].keys).to eq(%w[code kind message data])
    end

    # The 504 is this app's: shared.yml changes the default 408.
    it "uses the status the catalog gives a default kind, not Servus's" do
      get "/proving/http/kinds/timeout"

      expect(response).to have_http_status(504)
    end
  end

  describe "a Base controller with no rescue_from" do
    describe "locally (the debug page)" do
      kinds.each do |kind, status|
        it "answers a #{kind} failure with #{status}" do
          get "/proving/http/plain/kinds/#{kind}"

          expect(response).to have_http_status(status)
        end
      end

      it "shows the failure's code and message, and never the description" do
        get "/proving/http/plain/kinds/forbidden"

        expect(response.body).to include("Servus::Failure::Forbidden")
        expect(response.body).to include("proving_http.kinds.forbidden: The Hand will not hear you")
        expect(response.body).not_to include("SECRET")
      end
    end

    describe "in production (the public error page)" do
      around { |example| with_public_exceptions(&example) }

      kinds.each do |kind, status|
        it "answers a #{kind} failure with #{status}" do
          get "/proving/http/plain/kinds/#{kind}", headers: { "Accept" => "application/json" }

          expect(response).to have_http_status(status)
          expect(json["status"]).to eq(status)
        end
      end

      # Rails's own body: the status and its name, nothing of the failure.
      it "tells a JSON client only the status, not the code or the message" do
        get "/proving/http/plain/kinds/not_found", headers: { "Accept" => "application/json" }

        expect(json).to eq("status" => 404, "error" => "Not Found")
      end

      it "renders public/404.html for an HTML client" do
        get "/proving/http/plain/kinds/not_found"

        expect(response.media_type).to eq("text/html")
        expect(response.body).to include("The page you were looking for doesn't exist")
        expect(response.body).not_to include("proving_http")
      end

      # Rails has public pages for 400, 404, 406, 422 and 500 only. Any other
      # kind gets its status and an empty body: an app that wants more adds
      # public/<status>.html, or rescues Servus::Failure itself.
      it "has an empty body for a kind with no public page" do
        get "/proving/http/plain/kinds/locked"

        expect(response).to have_http_status(423)
        expect(response.body).to be_empty
      end

      # Rails names the status from Rack's table, and falls back to "Internal
      # Server Error" for one Rack does not name: both custom kinds here.
      it "names a custom kind's status as Rack does, or as a 500 when Rack has no name for it" do
        get "/proving/http/plain/kinds/sworn_silence", headers: { "Accept" => "application/json" }

        expect(json).to eq("status" => 499, "error" => "Internal Server Error")
      end

      it "never shows the description, or the message" do
        kinds.each_key do |kind|
          get "/proving/http/plain/kinds/#{kind}", headers: { "Accept" => "application/json" }

          expect(response.body).not_to include("SECRET")
          expect(response.body).not_to include(Servus::Errors.catalog[:"proving_http.kinds.#{kind}"].message)
        end
      end
    end
  end

  # ---------------------------------------------------------------------------
  # error!: raised inside the service, raised on by call_service
  # ---------------------------------------------------------------------------
  describe "a service that raises with error!" do
    it "is answered by the API controller's rescue_from with the status of its kind" do
      get "/proving/http/summons/Unknown"

      expect(response).to have_http_status(:not_found)
      expect(json["error"]).to eq("code" => "proving_http.raven.lost", "kind" => "not_found",
                                  "message" => "The raven was lost over the Neck", "data" => nil)
    end

    it "is answered by Rails with the status of its kind when nothing rescues it" do
      get "/proving/http/plain/summons/Unknown"

      expect(response).to have_http_status(:not_found)
    end

    it "is the Failure subclass of its kind, raised out of the request" do
      with_exceptions_raised do
        expect { get "/proving/http/plain/summons/Unknown" }
          .to raise_error(Servus::Failure::NotFound) { |failure| expect(failure.error.code).to eq(:"proving_http.raven.lost") }
      end
    end

    it "succeeds for a house the ravens can find" do
      get "/proving/http/summons/Stark"

      expect(json).to eq("summons" => { "summoned" => "Stark" })
    end

    it "succeeds the same in the Base controller" do
      get "/proving/http/plain/summons/Stark"

      expect(json).to eq("summons" => { "summoned" => "Stark" })
    end
  end
end
