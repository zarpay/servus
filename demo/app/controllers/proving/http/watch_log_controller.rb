# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::WatchLogController — the Night's Watch, as a body
    # =========================================================================
    #
    # Features exercised:
    #   - stream_body in a controller WITHOUT ActionController::Live: the body
    #     is a lazy Enumerator that Rack reads after the action has returned
    #   - A failure part-way: the body ends, the failure is logged
    #
    # Compare WatchController: there the stream is read inside the action.
    # Here it is read by the server once the action is over, so the spec
    # checks what the stream's producer sees of the request's context.
    class WatchLogController < ApiController
      # GET /proving/http/watch_log?nights=3
      def show
        nights = call_service(Proving::Http::WatchTheWall::Service,
                              { nights: params.fetch(:nights, 3).to_i, breach_at: params[:breach_at]&.to_i }.compact)

        stream_body(nights, content_type: "application/x-ndjson") { |night| "#{night.to_json}\n" }
      end
    end
  end
end
