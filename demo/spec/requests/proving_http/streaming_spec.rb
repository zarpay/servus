# frozen_string_literal: true

require "rails_helper"
require "puma"
require "puma/server"
require "net/http"

# =============================================================================
# Streaming responses: server-sent events and a streamed body
# =============================================================================
#
# Features exercised:
#   - stream_sse in an ActionController::Live action: headers, one event per
#     value, a terminating `error` event for a failure part-way
#   - A failure before the stream: an ordinary failure response
#   - An exception nothing declares, part-way through
#   - String values, and the sse_events helper reading them
#   - stream_body without ActionController::Live: read by the server after
#     the action, a failure part-way logged
#   - The request's context while a stream is produced
#   - call.servus and stream.servus for a streamed request
#   - The headers a real server (Puma) sends, which rack-test cannot show
#
# Proving::Http::WatchTheWall::Service reports one value per night.
RSpec.describe "Proving::Http: streaming responses", type: :request do
  include ProvingHttpHelpers
  include Servus::Testing::StreamHelpers

  let(:house) { create(:house, name: "Mormont") }
  let(:headers) { { "X-House-Id" => house.id.to_s, "X-Request-Id" => "req-the-wall" } }

  # ---------------------------------------------------------------------------
  # Server-sent events
  # ---------------------------------------------------------------------------
  describe "server-sent events" do
    it "is an event stream with a 200" do
      get "/proving/http/watch", params: { nights: 2 }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/event-stream")
    end

    it "sends one event per value, named as the action chose" do
      get "/proving/http/watch", params: { nights: 3 }
      events = sse_events(response)

      expect(events.map(&:event)).to eq(%w[night night night])
      expect(events.map { |event| event.data["night"] }).to eq([1, 2, 3])
    end

    describe "a failure part-way" do
      before { get "/proving/http/watch", params: { nights: 4, breach_at: 3 } }

      it "keeps the 200 already sent, and the events before it" do
        expect(response).to have_http_status(:ok)
        expect(sse_events(response).first(2).map { |event| event.data["night"] }).to eq([1, 2])
      end

      it "ends with an `error` event carrying the error, and nothing after it" do
        events = sse_events(response)

        expect(events.map(&:event)).to eq(%w[night night error])
        expect(events.last.data).to eq("code" => "proving_http.watch.wall_breached", "kind" => "gone",
                                       "message" => "The Wall was breached on night 3",
                                       "data" => { "night" => 3 })
      end

      it "never sends the catalog's description" do
        expect(response.body).not_to include("SECRET")
      end
    end

    it "sends only the `error` event for a failure before the first value" do
      get "/proving/http/watch", params: { nights: 2, breach_at: 1 }

      expect(sse_events(response).map(&:event)).to eq(%w[error])
    end

    # Nothing has been sent yet, so the failure is an ordinary one: the
    # controller's rescue_from answers with JSON and the status of its kind.
    it "answers a failure before the stream like any other failure" do
      get "/proving/http/watch", params: { nights: 0 }

      expect(response).to have_http_status(:locked)
      expect(response.media_type).to eq("application/json")
      expect(json["error"]["code"]).to eq("proving_http.petition.court.adjourned")
    end

    # The exception propagates out of the stream (no rescue_from declares
    # it). The 200 is already sent, so ActionController::Live logs it and
    # closes the stream: the client sees the stream end with no `error`
    # event, as if every night had been reported.
    describe "an exception nothing declares, part-way" do
      it "ends the events where it was raised, with no `error` event" do
        get "/proving/http/watch", params: { nights: 3, collapse_at: 2 }

        expect(response).to have_http_status(:ok)
        expect(sse_events(response).map(&:event)).to eq(%w[night])
      end

      it "is reported in stream.servus, and logged by Rails" do
        io = StringIO.new
        logger = ActionController::Base.logger
        ActionController::Base.logger = ActiveSupport::Logger.new(io)

        streams = notifications("stream.servus") { get "/proving/http/watch", params: { nights: 3, collapse_at: 2 } }

        expect(streams.first[:exception_object]).to be_a(Proving::Http::WatchTheWall::Service::WallFell)
        expect(io.string).to include("WallFell (the Wall fell on night 2)")
      ensure
        ActionController::Base.logger = logger
      end
    end

    describe "String values" do
      before { get "/proving/http/watch", params: { nights: 2, words: 1 } }

      # Rails's SSE writes a String as it is, not as JSON, one `data:` line per
      # line of the String. A browser's EventSource joins them back with "\n".
      it "sends each String as-is, a data line per line" do
        expect(response.body).to eq("event: night\ndata: Night 1:\ndata: all quiet\n\n" \
                                    "event: night\ndata: Night 2:\ndata: all quiet\n\n")
      end

      it "can be read back with sse_events" do
        pending "gem bug: sse_events JSON-parses every data line, and keeps only the last line of an event"

        expect(sse_events(response).map(&:data)).to eq(["Night 1:\nall quiet", "Night 2:\nall quiet"])
      end
    end

    describe "the request's context" do
      before { get "/proving/http/watch", params: { nights: 2 }, headers: headers }

      # The Live action runs on its own thread; the context is set there.
      it "reaches the stream's producer, which runs inside the action" do
        reported = sse_events(response).map(&:data)

        expect(reported).to all(include("correlation_id" => "req-the-wall", "actor" => house.to_global_id.to_s,
                                         "attributes" => { "via" => "api" }))
      end

      it "makes the call that returned the stream the cause of what the stream does" do
        pending "gem bug: a Stream is produced outside the context of the call that made it"

        calls = notifications("call.servus") { get "/proving/http/watch", params: { nights: 1 }, headers: headers }
        reported = sse_events(response).first.data

        expect(reported["causation_id"]).to eq(calls.first[:id])
      end
    end

    it "sends call.servus for the call, then stream.servus once the events are written" do
      sent = []
      subscriber = ActiveSupport::Notifications.subscribe(/\A(call|stream)\.servus\z/) do |event|
        sent << [event.name, event.payload.slice(:outcome, :written, :error)]
      end

      get "/proving/http/watch", params: { nights: 3, breach_at: 3 }

      expect(sent.map(&:first)).to eq(%w[call.servus stream.servus])
      expect(sent.first.last).to eq(outcome: :success)
      expect(sent.last.last[:written]).to eq(2)
      expect(sent.last.last[:error].code).to eq(:"proving_http.watch.wall_breached")
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
  end

  # ---------------------------------------------------------------------------
  # stream_body without ActionController::Live
  # ---------------------------------------------------------------------------
  describe "a streamed body" do
    it "sends a line per value, with the content type the action chose" do
      get "/proving/http/watch_log", params: { nights: 3 }

      expect(response.media_type).to eq("application/x-ndjson")
      expect(response.body.lines.map { |line| JSON.parse(line)["night"] }).to eq([1, 2, 3])
    end

    it "sets Last-Modified, so Rack::ETag does not read the whole body" do
      get "/proving/http/watch_log", params: { nights: 1 }

      expect(response.headers["Last-Modified"]).to be_present
      expect(response.headers["ETag"]).to be_nil
    end

    describe "a failure part-way" do
      it "ends the body with the last value before it, and a 200" do
        get "/proving/http/watch_log", params: { nights: 4, breach_at: 3 }

        expect(response).to have_http_status(:ok)
        expect(response.body.lines.size).to eq(2)
        expect(response.body).not_to include("wall_breached")
      end

      it "is logged, as the docs promise" do
        io = StringIO.new
        original = Servus.config.logger
        Servus.config.logger = ActiveSupport::Logger.new(io)

        get "/proving/http/watch_log", params: { nights: 4, breach_at: 3 }

        expect(io.string).to include("Proving::Http::WatchTheWall::Service stream failed after 2 values " \
                                     "with error: proving_http.watch.wall_breached")
      ensure
        Servus.config.logger = original
      end
    end

    # Without Live, Rack reads the body after the action has returned, and
    # the default context ends with the action. What the stream does is then
    # outside the request's context: no actor, and a correlation id of its own
    # for any call or event it makes.
    describe "the request's context" do
      before { get "/proving/http/watch_log", params: { nights: 2 }, headers: headers }

      it "reaches the stream's producer" do
        pending "gem bug: a Stream read after the action (stream_body without Live) loses the request's context"

        reported = response.body.lines.map { |line| JSON.parse(line) }

        expect(reported).to all(include("correlation_id" => "req-the-wall", "actor" => house.to_global_id.to_s))
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Over a real server
  # ---------------------------------------------------------------------------
  #
  # rack-test reads a Live body to the end before the spec sees it, so it
  # cannot show what a client gets on the wire (it even shows an ETag on an
  # event stream). These run the app in Puma and read the response with
  # Net::HTTP. They make no database writes: Puma's threads do not share the
  # spec's transaction.
  describe "over a real server" do
    around do |example|
      @server = Puma::Server.new(Rails.application)
      @server.add_tcp_listener("127.0.0.1", 0)
      @server.run
      example.run
    ensure
      @server&.stop(true)
    end

    def fetch(path)
      Net::HTTP.get_response(URI("http://127.0.0.1:#{@server.connected_ports.first}#{path}"))
    end

    it "sends server-sent events chunked, uncached and with no ETag" do
      reply = fetch("/proving/http/watch?nights=2")

      expect(reply["content-type"]).to eq("text/event-stream")
      expect(reply["cache-control"]).to eq("no-cache")
      expect(reply["transfer-encoding"]).to eq("chunked")
      expect(reply["etag"]).to be_nil
      expect(reply["content-length"]).to be_nil
    end

    it "ends the events with the `error` event on the wire" do
      reply = fetch("/proving/http/watch?nights=3&breach_at=2")

      expect(reply.body).to end_with("event: error\ndata: #{{ code: 'proving_http.watch.wall_breached', kind: 'gone',
                                                              message: 'The Wall was breached on night 2',
                                                              data: { night: 2 } }.to_json}\n\n")
    end

    it "sends a streamed body chunked, with Last-Modified and no ETag" do
      reply = fetch("/proving/http/watch_log?nights=2")

      expect(reply["transfer-encoding"]).to eq("chunked")
      expect(reply["last-modified"]).to be_present
      expect(reply["etag"]).to be_nil
      expect(reply.body.lines.size).to eq(2)
    end
  end
end
