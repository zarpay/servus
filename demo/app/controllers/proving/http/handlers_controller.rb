# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::HandlersController — every shape of on.complete / on.decline
    # =========================================================================
    #
    # Features exercised:
    #   - on.complete rendering, and on.complete returning a value
    #   - on.decline by full code, by group, by kind, by several kinds, and
    #     by a code and a kind together
    #   - A catch-all on.decline, last and first
    #   - A failure handler that renders nothing: an optional step
    #   - A handler that renders ends the action; after_action still runs
    #   - No block and no render: ActionController::API's implicit 204
    #   - A misspelt code or an unknown kind in a handler
    #
    # Each handler answers with `handled_by`, so a spec can tell which one ran.
    # Failures no handler matches go to ApiController's rescue_from.
    class HandlersController < ApiController
      after_action { response.headers["X-Hand-Heard"] = action_name }

      # POST /proving/http/handlers/judge
      def judge
        call_service(Proving::Http::Petition::Service, petition_params) do |on|
          on.complete { |data| render json: { granted: data.as_json }, status: :created }

          on.decline(:"proving_http.petition.denied") { |error| answer(error, "code") }
          on.decline(:"proving_http.petition.court") { |error| answer(error, "group") }
          on.decline(kind: :not_found) { |error| answer(error, "kind") }
          on.decline(kind: %i[timeout gateway_timeout]) { |error| answer(error, "kinds") }
          on.decline(:"proving_http.petition.unheard", kind: :oath_broken) { |error| answer(error, "code_or_kind") }
        end
      end

      # POST /proving/http/handlers/judge_all
      #
      # The same handlers, and a last one with no name for everything else.
      def judge_all
        call_service(Proving::Http::Petition::Service, petition_params) do |on|
          on.decline(:"proving_http.petition.denied") { |error| answer(error, "code") }
          on.decline { |error| answer(error, "fallback") }
        end
      end

      # POST /proving/http/handlers/fallback_first
      #
      # The first match wins, so a handler with no name written first takes
      # every failure, the denied one included.
      def fallback_first
        call_service(Proving::Http::Petition::Service, petition_params) do |on|
          on.decline { |error| answer(error, "fallback") }
          on.decline(:"proving_http.petition.denied") { |error| answer(error, "code") }
        end
      end

      # POST /proving/http/handlers/optional
      #
      # An unavailable court is not the end of the world: the handler gives
      # back a stand-in, and the action carries on and renders it.
      def optional
        petition = call_service(Proving::Http::Petition::Service, petition_params) do |on|
          on.decline(kind: :unavailable) { |error| { petitioner: "nobody", plea: error.message } }
        end

        render json: { petition: petition.as_json, failed: @result.declined? }
      end

      # POST /proving/http/handlers/value
      #
      # on.complete hands back part of the data, and the action renders it.
      def value
        petitioner = call_service(Proving::Http::Petition::Service, petition_params) do |on|
          on.complete(&:petitioner)
        end

        render json: { petitioner: petitioner }
      end

      # POST /proving/http/handlers/silent
      #
      # No block and no render. ActionController::API has no templates, so
      # Rails answers 204 No Content.
      def silent
        call_service(Proving::Http::Petition::Service, petition_params)
      end

      # POST /proving/http/handlers/accept
      #
      # `head` is a render, so a success ends the action here. A failure's
      # handler renders nothing, so for a failure the action goes on to the
      # render below.
      def accept
        refusal = call_service(Proving::Http::Petition::Service, petition_params) do |on|
          on.complete { head :accepted }
          on.decline(&:message)
        end

        render json: { refused: refusal }
      end

      # POST /proving/http/handlers/misspelt
      #
      # A code that is not in the catalog.
      def misspelt
        call_service(Proving::Http::Petition::Service, petition_params) do |on|
          on.decline(:"proving_http.petition.denide") { |error| answer(error, "typo") }
        end
      end

      # POST /proving/http/handlers/unknown_kind
      def unknown_kind
        call_service(Proving::Http::Petition::Service, petition_params) do |on|
          on.decline(kind: :treason) { |error| answer(error, "typo") }
        end
      end

      private

      # Renders which handler ran, with the error and the status of its kind.
      def answer(error, handled_by)
        render json: { handled_by: handled_by, error: error.to_h },
               status: Servus::Codes.catalog.kinds.status(error.kind)
      end
    end
  end
end
