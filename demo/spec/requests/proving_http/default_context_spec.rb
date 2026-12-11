# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# config.default_context in requests
# =============================================================================
#
# Features exercised:
#   - The app's default_context (config/initializers/servus.rb): the acting
#     house from Current as the actor, `via: "api"` as an attribute, the
#     request id as the correlation id
#   - The request id Rails takes from X-Request-Id, sanitizes, or makes up
#   - Where it applies: around the action, not in before_action,
#     around_action or after_action callbacks
#   - before_action order: the base controller's runs first and sets Current
#   - A controller that never sets Current
#   - Current reset between requests
#   - Other default_context lambdas: none, one naming the correlation id, one
#     calling controller methods, one returning nil, one that raises
#   - Concurrent requests keeping their own contexts
#
# Proving::Http::ContextController calls Proving::Http::ReadContext::Service
# from each callback and from the action, and answers with what each saw.
RSpec.describe "Proving::Http: the default context in requests", type: :request do
  include ProvingHttpHelpers

  let(:house) { create(:house, name: "Tarth") }
  let(:gid) { house.to_global_id.to_s }

  def read_context(headers = {})
    get "/proving/http/context", headers: { "X-House-Id" => house.id.to_s, "X-Request-Id" => "req-tarth" }.merge(headers)
  end

  # Runs the example with another default_context, and puts the app's back.
  def with_default_context(lambda)
    original = Servus.config.default_context
    Servus.config.default_context = lambda
    yield
  ensure
    Servus.config.default_context = original
  end

  describe "around the action" do
    before { read_context }

    it "has the acting house as the actor" do
      expect(json["during"]["actor"]).to eq(gid)
    end

    it "has the request id as the correlation id" do
      expect(json["during"]["correlation_id"]).to eq("req-tarth")
      expect(json["request_id"]).to eq("req-tarth")
    end

    it "has the lambda's other keys as attributes" do
      expect(json["during"]["attributes"]).to eq("via" => "api")
    end

    it "makes the call its own cause, with nothing above it" do
      expect(json["during"]["causation_id"]).to be_present
    end
  end

  describe "the request id" do
    it "is made up by Rails when the client sends none, and is the correlation id" do
      get "/proving/http/context", headers: { "X-House-Id" => house.id.to_s }

      expect(json["during"]["correlation_id"]).to eq(response.headers["X-Request-Id"])
      expect(json["during"]["correlation_id"]).to match(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
    end

    it "is the client's, sanitized by Rails, when it sends one with unsafe characters" do
      read_context("X-Request-Id" => "req<script>tarth")

      expect(json["during"]["correlation_id"]).to eq("reqscripttarth")
    end

    it "is different for each request" do
      get "/proving/http/context"
      first = json["during"]["correlation_id"]
      get "/proving/http/context"

      expect(json["during"]["correlation_id"]).not_to eq(first)
    end
  end

  # "It runs around the action alone, after the before_action callbacks
  # [...] A service called from a before_action or an after_action runs
  # outside it." (site/rails/controllers.md)
  describe "in the callbacks" do
    before { read_context }

    it "is not in effect in a before_action, which starts a correlation of its own" do
      expect(json["before"]).to include("actor" => nil, "attributes" => {})
      expect(json["before"]["correlation_id"]).not_to eq("req-tarth")
    end

    it "is not in effect in an around_action, before it yields" do
      expect(json["around"]).to include("actor" => nil, "attributes" => {})
      expect(json["around"]["correlation_id"]).not_to eq("req-tarth")
    end

    it "is not in effect in an after_action" do
      expect(response.headers["X-After-Actor"]).to eq("")
      expect(response.headers["X-After-Correlation-Id"]).not_to eq("req-tarth")
    end

    it "gives each call outside it a correlation of its own" do
      ids = [json["before"]["correlation_id"], json["around"]["correlation_id"],
             response.headers["X-After-Correlation-Id"]]

      expect(ids.uniq.size).to eq(3)
    end
  end

  # ApiController's before_action sets Current.house; ContextController's own
  # runs after it, and the action after both. Current is set by the time
  # the lambda runs, though not yet a context.
  it "sees Current as the base controller's before_action set it" do
    read_context

    expect(json["during"]["actor"]).to eq(gid)
  end

  describe "with no acting house" do
    it "has a nil actor when the header names no house" do
      get "/proving/http/context", headers: { "X-House-Id" => "0" }

      expect(json["during"]).to include("actor" => nil, "attributes" => { "via" => "api" })
    end

    it "has a nil actor in a controller that never sets Current, whatever the header says" do
      get "/proving/http/open_gate", headers: { "X-House-Id" => house.id.to_s, "X-Request-Id" => "req-gate" }

      expect(json["during"]).to include("actor" => nil, "correlation_id" => "req-gate",
                                        "attributes" => { "via" => "api" })
    end

    it "does not keep the house of an earlier request" do
      read_context
      get "/proving/http/open_gate"

      expect(json["during"]["actor"]).to be_nil
    end
  end

  # ---------------------------------------------------------------------------
  # Other lambdas
  # ---------------------------------------------------------------------------
  describe "with no default_context" do
    around { |example| with_default_context(nil, &example) }

    # Unset, Servus leaves the action alone: every call starts a correlation
    # of its own, and the request id is not used.
    it "gives the call a correlation of its own, not the request id" do
      read_context

      expect(json["during"]).to include("actor" => nil, "attributes" => {})
      expect(json["during"]["correlation_id"]).to be_present
      expect(json["during"]["correlation_id"]).not_to eq("req-tarth")
    end
  end

  describe "with a lambda that names the correlation id" do
    around do |example|
      with_default_context(-> { { correlation_id: request.headers["X-Trace-Id"] } }, &example)
    end

    it "uses the one it names over the request id" do
      read_context("X-Trace-Id" => "trace-of-the-sword")

      expect(json["during"]["correlation_id"]).to eq("trace-of-the-sword")
    end

    it "falls back to the request id when it names nil" do
      read_context

      expect(json["during"]["correlation_id"]).to eq("req-tarth")
    end
  end

  describe "with a lambda that calls the controller's methods" do
    around do |example|
      with_default_context(-> { { actor: "controller:#{controller_name}", action: action_name } }, &example)
    end

    it "runs inside the controller" do
      read_context

      expect(json["during"]).to include("actor" => "controller:context", "attributes" => { "action" => "show" })
    end

    it "runs inside each controller, Base or API" do
      get "/proving/http/open_gate"

      expect(json["during"]["actor"]).to eq("controller:open_gate")
    end
  end

  describe "with a lambda that returns nil" do
    around { |example| with_default_context(-> {}, &example) }

    it "still runs the action in a context with the request id" do
      read_context

      expect(json["during"]).to include("actor" => nil, "attributes" => {}, "correlation_id" => "req-tarth")
    end
  end

  describe "with a lambda that raises" do
    around { |example| with_default_context(-> { raise KeyError, "no such house" }, &example) }

    it "declines the request before the action runs" do
      calls = notifications("call.servus") do
        expect { read_context }.to raise_error(KeyError, "no such house")
      end

      # Only the before_action's and the around_action's calls: the action's never ran.
      expect(calls.size).to eq(2)
    end
  end

  # ---------------------------------------------------------------------------
  # Concurrency
  # ---------------------------------------------------------------------------
  #
  # The context lives in ActiveSupport::IsolatedExecutionState, one per
  # thread. Each thread here has its own integration session, as each Puma
  # thread has its own request.
  it "keeps concurrent requests apart" do
    houses = Array.new(4) { |index| create(:house, name: "House #{index}") }
    # Rails loads the routes on the first request; do it before the threads race to.
    get "/proving/http/open_gate"

    seen = houses.each_with_index.map do |each_house, index|
      Thread.new do
        session = ActionDispatch::Integration::Session.new(Rails.application)
        Array.new(5) do |round|
          session.get "/proving/http/context", headers: { "X-House-Id" => each_house.id.to_s,
                                                          "X-Request-Id" => "req-#{index}-#{round}" }
          during = JSON.parse(session.response.body)["during"]
          [during["actor"], during["correlation_id"], each_house.to_global_id.to_s, "req-#{index}-#{round}"]
        end
      end
    end.flat_map(&:value)

    expect(seen).to all(satisfy { |actor, correlation, want_actor, want_correlation|
      actor == want_actor && correlation == want_correlation
    })
  end
end
