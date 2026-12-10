# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Servus::InvalidArgumentsError in a request
# =============================================================================
#
# Features exercised:
#   - Params that break a service's arguments schema, from a query string,
#     a form and a JSON body
#   - Rails answering Servus::InvalidArgumentsError with a 422 on its own,
#     because the railtie registers it in rescue_responses: in an
#     ActionController::API controller and an ActionController::Base one,
#     locally and in production
#   - A controller that rescues it to give the client a body of its own
#   - The exception is not a Servus::Failure: rescue_from Servus::Failure
#     does not see it, and nothing is logged as a failure
RSpec.describe "Proving::Http: invalid arguments", type: :request do
  include ProvingHttpHelpers

  it "is registered with Rails as a 422" do
    expect(ActionDispatch::ExceptionWrapper.rescue_responses["Servus::InvalidArgumentsError"]).to eq(422)
  end

  describe "in a Base controller that does not rescue it" do
    # A query string carries only Strings, so "10" is not the integer the
    # schema wants.
    it "is answered with a 422" do
      get "/proving/http/plain/petitions", params: { petitioner: "Ser Davos", gold: "10" }

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "shows what the schema refused on the local debug page" do
      get "/proving/http/plain/petitions", params: { petitioner: "Ser Davos", gold: "10" }

      expect(response.body).to include("Servus::InvalidArgumentsError")
      expect(response.body).to include("value at `/gold` is not an integer")
    end

    it "tells a JSON client in production only that it was a 422" do
      with_public_exceptions do
        get "/proving/http/plain/petitions", params: { petitioner: "Ser Davos", gold: "10" },
                                             headers: { "Accept" => "application/json" }
      end

      expect(json).to eq("status" => 422, "error" => "Unprocessable Content")
    end

    it "renders public/422.html for an HTML client in production" do
      with_public_exceptions { get "/proving/http/plain/petitions", params: { petitioner: "" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("The change you wanted was rejected")
    end

    it "is raised out of the request with the service and the refusal in its message" do
      with_exceptions_raised do
        expect { get "/proving/http/plain/petitions", params: { petitioner: "" } }
          .to raise_error(Servus::InvalidArgumentsError,
                          %r{Invalid arguments for Proving::Http::Petition::Service: .*/petitioner})
      end
    end

    it "is a Servus::ValidationError and not a Servus::Failure" do
      expect(Servus::InvalidArgumentsError.ancestors).to include(Servus::ValidationError)
      expect(Servus::InvalidArgumentsError.ancestors).not_to include(Servus::Failure)
    end

    it "passes once the params satisfy the schema" do
      get "/proving/http/plain/petitions", params: { petitioner: "Ser Davos" }

      expect(response).to have_http_status(:ok)
    end
  end

  describe "in an API controller whose rescue_from Servus::Failure does not see it" do
    it "is answered by Rails with a 422, not the controller's envelope" do
      post "/proving/http/petitions", params: { petition: { petitioner: "Ser Davos", gold: -5 } }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).not_to include('"error":{"code"')
    end
  end

  describe "in a controller that rescues it" do
    it "renders the controller's own body with a 422" do
      post "/proving/http/rescuing/petitions", params: { petitioner: "Ser Davos", gold: "a chest of gold" }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(json).to eq("error" => {
                           "code" => "invalid_arguments",
                           "message" => "Invalid arguments for Proving::Http::Petition::Service: " \
                                        "value at `/gold` is not an integer"
                         })
    end

    it "lists every refusal in the one message" do
      post "/proving/http/rescuing/petitions", params: { petitioner: "", gold: -1 }, as: :json

      expect(json["error"]["message"]).to include("/petitioner").and include("/gold")
    end

    it "carries no structured list of what was refused, only the message" do
      error = begin
        Proving::Http::Petition::Service.call(petitioner: "")
      rescue Servus::InvalidArgumentsError => e
        e
      end

      expect(error.instance_variables).to be_empty
    end
  end

  describe "around the call" do
    it "sends call.servus with an :exception outcome and the exception, and no response" do
      calls = notifications("call.servus") do
        get "/proving/http/plain/petitions", params: { petitioner: "Ser Davos", gold: "10" }
      end

      expect(calls.size).to eq(1)
      expect(calls.first).to include(outcome: :exception, service: Proving::Http::Petition::Service)
      expect(calls.first[:exception_object]).to be_a(Servus::InvalidArgumentsError)
      expect(calls.first).not_to have_key(:response)
    end

    it "logs a validation error, not a failure" do
      io = StringIO.new
      original = Servus.config.logger
      Servus.config.logger = ActiveSupport::Logger.new(io)

      get "/proving/http/plain/petitions", params: { petitioner: "Ser Davos", gold: "10" }

      expect(io.string).to include("Proving::Http::Petition::Service validation error")
      expect(io.string).not_to include("Proving::Http::Petition::Service failed")
    ensure
      Servus.config.logger = original
    end
  end
end
