# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# The notifications a request sends
# =============================================================================
#
# Features exercised:
#   - call.servus once per service call a request makes, nested calls
#     included, sent before Rails's process_action.action_controller ends
#   - The call tree of a request: the request id as the correlation id, the
#     action's call with no cause, a nested call caused by it
#   - Outcomes in a request: :complete, :decline with its code and kind, and
#     :exception for error! and for invalid arguments
#   - The arguments as call_service passed them, from strong params
#   - Calls made in callbacks, outside the default context
RSpec.describe "Proving::Http: notifications per request", type: :request do
  include ProvingHttpHelpers

  let(:house) { create(:house, name: "Seaworth") }

  def petition(verdict = nil)
    post "/proving/http/handlers/judge", params: { petitioner: "Ser Davos", verdict: verdict }.compact,
                                         headers: { "X-House-Id" => house.id.to_s, "X-Request-Id" => "req-onion" },
                                         as: :json
  end

  describe "a granted petition" do
    let!(:calls) { notifications("call.servus") { petition } }

    it "sends call.servus for the action's call and the call nested in it" do
      expect(calls.map { |call| call[:service] })
        .to contain_exactly(Proving::Http::Petition::Service, Proving::Http::ReadContext::Service)
    end

    it "puts both in the request's correlation" do
      expect(calls.map { |call| call[:correlation_id] }.uniq).to eq(["req-onion"])
    end

    it "gives the action's call no cause, and makes it the cause of the nested one" do
      outer = calls.find { |call| call[:service] == Proving::Http::Petition::Service }
      inner = calls.find { |call| call[:service] == Proving::Http::ReadContext::Service }

      expect(outer[:causation_id]).to be_nil
      expect(inner[:causation_id]).to eq(outer[:id])
    end

    it "carries the arguments call_service turned the params into" do
      outer = calls.find { |call| call[:service] == Proving::Http::Petition::Service }

      expect(outer[:args]).to eq(petitioner: "Ser Davos")
    end

    it "reports a completed call, with the response, timings and database work" do
      expect(calls).to all(include(outcome: :complete, code: nil, kind: nil))
      expect(calls).to all(include(:response, :duration_ms, :db_queries, :db_runtime_ms))
    end
  end

  it "sends call.servus with :decline, the code and the kind, for a decline a handler answered" do
    calls = notifications("call.servus") { petition("proving_http.petition.denied") }

    expect(calls.size).to eq(1)
    expect(calls.first).to include(outcome: :decline, code: :"proving_http.petition.denied", kind: :forbidden,
                                   correlation_id: "req-onion")
  end

  it "sends the same for a decline rescue_from answered" do
    calls = notifications("call.servus") { petition("proving_http.kinds.unavailable") }

    expect(calls.first).to include(outcome: :decline, code: :"proving_http.kinds.unavailable", kind: :unavailable)
  end

  # error! raises out of the call, so to the notification it is an exception
  # like any other, without the code and kind a returned decline has. The
  # code is on the exception.
  it "sends :exception for error!, with the Servus::Error as the exception" do
    calls = notifications("call.servus") { get "/proving/http/summons/Unknown" }

    expect(calls.first[:outcome]).to eq(:exception)
    expect(calls.first).not_to have_key(:code)
    expect(calls.first[:exception_object]).to be_a(Servus::Error::NotFound)
    expect(calls.first[:exception_object].reason.code).to eq(:"proving_http.raven.lost")
  end

  # The log line is the one for any exception: at error level, and named
  # "uncaught", though error! is how the service chose to fail.
  it "logs error! as an uncaught exception" do
    io = StringIO.new
    original = Servus.config.logger
    Servus.config.logger = ActiveSupport::Logger.new(io)

    get "/proving/http/summons/Unknown"

    expect(io.string).to include("Proving::Http::SummonByRaven::Service uncaught exception: " \
                                 "Servus::Error::NotFound - proving_http.raven.lost: The raven was lost over the Neck")
  ensure
    Servus.config.logger = original
  end

  it "sends call.servus before Rails's process_action.action_controller ends" do
    names = []
    subscriber = ActiveSupport::Notifications.subscribe(/\A(call\.servus|process_action\.action_controller)\z/) do |event|
      names << event.name
    end

    petition

    expect(names).to eq(%w[call.servus call.servus process_action.action_controller])
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  it "sends one call.servus per call, callbacks included, each callback's in a correlation of its own" do
    calls = notifications("call.servus") do
      get "/proving/http/context", headers: { "X-Request-Id" => "req-onion" }
    end

    expect(calls.size).to eq(4)
    expect(calls.count { |call| call[:correlation_id] == "req-onion" }).to eq(1)
    expect(calls.map { |call| call[:correlation_id] }.uniq.size).to eq(4)
  end

  it "sends no call.servus for a request that never reaches a service" do
    calls = notifications("call.servus") { post "/proving/http/petitions", params: { petitioner: "x" } }

    expect(response).to have_http_status(:bad_request)
    expect(calls).to be_empty
  end
end
