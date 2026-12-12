# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::WatchController — the Night's Watch, as it happens
    # =========================================================================
    #
    # Features exercised:
    #   - stream_sse, which needs ActionController::Live
    #   - A decline before the stream, answered by ApiController's rescue_from
    #   - A decline part-way, which ends the events with a `decline` event
    #   - An exception nothing declares, part-way
    #   - String values sent as events
    #   - config.default_context in a Live action, which runs on its own thread
    class WatchController < ApiController
      include ActionController::Live

      # GET /proving/http/watch?nights=3&breach_at=2
      def show
        call_service(Proving::Http::WatchTheWall::Service, watch_params) do |on|
          on.complete { |nights| stream_sse(nights, event: "night") }
        end
      end

      private

      # Query params are Strings; the schema wants integers and a boolean.
      def watch_params
        {
          nights: params.fetch(:nights, 3).to_i,
          breach_at: params[:breach_at]&.to_i,
          collapse_at: params[:collapse_at]&.to_i,
          words: params[:words].present? || nil
        }.compact
      end
    end
  end
end
