# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# call_service and its handlers, through real routes
# =============================================================================
#
# Features exercised:
#   - on.success rendering, and returning a value the action renders
#   - on.failure by full code, by group, by kind, by several kinds, by a code
#     and a kind together, and with no name at all
#   - First match wins, whatever order the handlers are written in
#   - A failure no handler matches, raised to the controller's rescue_from
#   - A failure handler that renders nothing makes the step optional
#   - A handler that renders ends the action; after_action still runs
#   - No block, no render, in an ActionController::API controller: 204
#   - A misspelt code or an unknown kind in a handler
#
# Every request goes to Proving::Http::HandlersController, which answers with
# `handled_by` naming the handler that ran.
RSpec.describe "Proving::Http: call_service handlers", type: :request do
  include ProvingHttpHelpers

  def judge(action, verdict = nil)
    post "/proving/http/handlers/#{action}",
         params: { petitioner: "Ser Davos", verdict: verdict }.compact, as: :json
  end

  # ---------------------------------------------------------------------------
  # on.success
  # ---------------------------------------------------------------------------
  describe "on.success" do
    it "renders what the handler renders, with its status" do
      judge(:judge)

      expect(response).to have_http_status(:created)
      expect(json["granted"]).to include("petitioner" => "Ser Davos", "plea" => "justice")
    end

    it "hands the action the value it returns when it renders nothing" do
      judge(:value)

      expect(json).to eq("petitioner" => "Ser Davos")
    end

    it "ends the action when it renders with head" do
      judge(:accept)

      expect(response).to have_http_status(:accepted)
      expect(response.body).to be_empty
    end

    it "lets the action go on to its own render when the handler that ran rendered nothing" do
      judge(:accept, "proving_http.petition.denied")

      expect(response).to have_http_status(:ok)
      expect(json).to eq("refused" => "The Hand denies Ser Davos")
    end

    it "still runs after_action when the handler ended the action" do
      judge(:accept)

      expect(response.headers["X-Hand-Heard"]).to eq("accept")
    end
  end

  # ---------------------------------------------------------------------------
  # on.failure: which handler a failure reaches
  # ---------------------------------------------------------------------------
  describe "on.failure" do
    it "matches a full code" do
      judge(:judge, "proving_http.petition.denied")

      expect(json["handled_by"]).to eq("code")
      expect(response).to have_http_status(:forbidden)
    end

    it "matches every code in a group" do
      judge(:judge, "proving_http.petition.court.adjourned")
      adjourned = json["handled_by"]
      judge(:judge, "proving_http.petition.court.in_recess")

      expect([adjourned, json["handled_by"]]).to eq(%w[group group])
    end

    it "answers a group's code with the status of that code's own kind" do
      judge(:judge, "proving_http.petition.court.adjourned")

      expect(response).to have_http_status(:locked)
    end

    it "matches a kind" do
      judge(:judge, "proving_http.kinds.not_found")

      expect(json["handled_by"]).to eq("kind")
      expect(response).to have_http_status(:not_found)
    end

    it "matches any of several kinds" do
      judge(:judge, "proving_http.kinds.timeout")
      timeout = json["handled_by"]
      judge(:judge, "proving_http.kinds.gateway_timeout")

      expect([timeout, json["handled_by"]]).to eq(%w[kinds kinds])
    end

    describe "with a code and a kind together" do
      it "matches the code" do
        judge(:judge, "proving_http.petition.unheard")

        expect(json["handled_by"]).to eq("code_or_kind")
      end

      it "matches the kind, for a code it does not name" do
        judge(:judge, "proving_http.kinds.oath_broken")

        expect(json["handled_by"]).to eq("code_or_kind")
        expect(response).to have_http_status(418)
      end
    end

    it "passes the handler the error, with its data and interpolated message" do
      judge(:judge, "proving_http.petition.denied")

      expect(json["error"]).to eq("code" => "proving_http.petition.denied", "kind" => "forbidden",
                                  "message" => "The Hand denies Ser Davos",
                                  "data" => { "petitioner" => "Ser Davos" })
    end

    it "leaves the catalog's description out of what the handler renders" do
      judge(:judge, "proving_http.petition.denied")

      expect(response.body).not_to include("SECRET")
    end

    # A failure of the same kind as a handler's, but not in its group or of
    # its code, goes by. `unavailable` is a kind no handler of `judge` names.
    describe "a failure no handler matches" do
      it "is raised to the controller's rescue_from, which answers with its kind's status" do
        judge(:judge, "proving_http.kinds.unavailable")

        expect(response).to have_http_status(:service_unavailable)
        expect(json).not_to have_key("handled_by")
        expect(json["error"]["code"]).to eq("proving_http.kinds.unavailable")
      end

      # It is an exception, so the after_action callbacks are skipped, as for
      # any exception rescue_from answers. Only a handler that renders keeps them.
      it "skips after_action" do
        judge(:judge, "proving_http.kinds.unavailable")

        expect(response.headers["X-Hand-Heard"]).to be_nil
      end
    end
  end

  # ---------------------------------------------------------------------------
  # A handler with no name
  # ---------------------------------------------------------------------------
  describe "a failure handler with no name" do
    it "takes every failure the handlers before it did not" do
      %w[proving_http.kinds.unavailable proving_http.kinds.sworn_silence proving_http.petition.unheard].each do |verdict|
        judge(:judge_all, verdict)

        expect(json["handled_by"]).to eq("fallback"), verdict
      end
    end

    it "leaves the failures a handler before it takes" do
      judge(:judge_all, "proving_http.petition.denied")

      expect(json["handled_by"]).to eq("code")
    end

    it "takes them all when it is written first, the code it shadows included" do
      judge(:fallback_first, "proving_http.petition.denied")

      expect(json["handled_by"]).to eq("fallback")
    end

    # No on.success: a success with no handler is left to the action, which
    # in judge_all renders nothing, so ActionController::API answers 204.
    it "does not run for a success" do
      judge(:judge_all)

      expect(response).to have_http_status(:no_content)
    end
  end

  # ---------------------------------------------------------------------------
  # A failure handler that renders nothing
  # ---------------------------------------------------------------------------
  describe "an optional step" do
    it "goes on with the handler's value in place of the data" do
      judge(:optional, "proving_http.petition.unheard")

      expect(response).to have_http_status(:ok)
      expect(json).to eq("petition" => { "petitioner" => "nobody",
                                         "plea" => "The petition of Ser Davos went unheard" },
                         "failed" => true)
    end

    it "gets the data when the service succeeds" do
      judge(:optional)

      expect(json["petition"]).to include("petitioner" => "Ser Davos")
      expect(json["failed"]).to be(false)
    end

    it "still raises a failure its handler does not match" do
      judge(:optional, "proving_http.kinds.not_found")

      expect(response).to have_http_status(:not_found)
      expect(json["error"]["code"]).to eq("proving_http.kinds.not_found")
    end

    # "The failure is still logged" (site/rails/controllers.md).
    it "still logs the failure" do
      io = StringIO.new
      original = Servus.config.logger
      Servus.config.logger = ActiveSupport::Logger.new(io)

      judge(:optional, "proving_http.petition.unheard")

      expect(io.string).to include("Proving::Http::Petition::Service failed")
      expect(io.string).to include("proving_http.petition.unheard")
    ensure
      Servus.config.logger = original
    end
  end

  # ---------------------------------------------------------------------------
  # No block, and nothing rendered
  # ---------------------------------------------------------------------------
  describe "call_service with no block in an API controller that renders nothing" do
    it "answers 204 No Content for a success" do
      judge(:silent)

      expect(response).to have_http_status(:no_content)
      expect(response.body).to be_empty
    end

    it "raises a failure to rescue_from" do
      judge(:silent, "proving_http.kinds.gone")

      expect(response).to have_http_status(:gone)
    end
  end

  # ---------------------------------------------------------------------------
  # Typos in a handler
  # ---------------------------------------------------------------------------
  describe "a handler naming something the catalog does not have" do
    around { |example| with_exceptions_raised(&example) }

    it "raises Servus::Errors::UnknownCodeError for a misspelt code, and suggests the right one" do
      expect { judge(:misspelt, "proving_http.petition.denied") }
        .to raise_error(Servus::Errors::UnknownCodeError, /proving_http\.petition\.denied/)
    end

    it "raises it even when the service succeeds and no failure handler would run" do
      expect { judge(:misspelt) }.to raise_error(Servus::Errors::UnknownCodeError)
    end

    it "raises ArgumentError for an unknown kind" do
      expect { judge(:unknown_kind) }.to raise_error(ArgumentError, /treason/)
    end

    # The handlers are declared in the block, which call_service runs after
    # the service. So a typo is found only once the service has done its
    # work: a service that writes has written, and then the request is a 500.
    # The docs promise the typo "fails the first time the action runs"; it
    # should fail before the service runs, as building the handlers first
    # would do.
    it "is found before the service runs" do
      pending "gem bug: call_service declares the handlers only after the service has run"

      calls = notifications("call.servus") do
        expect { judge(:misspelt) }.to raise_error(Servus::Errors::UnknownCodeError)
      end

      expect(calls).to be_empty
    end
  end
end
