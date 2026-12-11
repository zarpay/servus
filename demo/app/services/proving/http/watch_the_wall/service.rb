# frozen_string_literal: true

module Proving
  module Http
    module WatchTheWall
      # =======================================================================
      # Proving::Http::WatchTheWall::Service — the Night's Watch reports
      # =======================================================================
      #
      # Features exercised:
      #   - `stream`, read by a controller as server-sent events and as a body
      #   - A decline before the stream starts (an ordinary decline response)
      #   - A decline part-way through the stream (`stream.reason`)
      #   - An exception nothing declares, raised part-way through
      #   - String values, of two lines each, as well as Hashes
      #   - Servus.context read while the stream is produced, which is after
      #     `call` has returned
      #
      # One value per night. Each Hash value says which context the night was
      # reported in, so a request spec can see whether the request's actor and
      # correlation id reach the code that produces a stream.
      class Service < ApplicationService
        # Raised by the Wall itself. No rescue_from declares it.
        class WallFell < StandardError; end

        schema(
          arguments: {
            type: "object",
            required: %w[nights],
            properties: {
              nights: { "type" => "integer", "minimum" => 0, "maximum" => 50 },
              breach_at: { "type" => "integer" },
              collapse_at: { "type" => "integer" },
              words: { "type" => "boolean", "default" => false }
            }
          },
          stream: { "type" => %w[object string] }
        )

        stream_validation :all

        def call
          # Before the stream: nothing has been sent, so this is an ordinary decline.
          decline(:"proving_http.petition.court.adjourned") if nights.zero?

          stream do |out|
            (1..nights).each do |night|
              decline(:"proving_http.watch.wall_breached", data: { night: night }) if night == breach_at
              raise WallFell, "the Wall fell on night #{night}" if night == collapse_at

              out << report(night)
            end
          end
        end

        private

        def report(night)
          # Two lines, as a raven's message might be.
          return "Night #{night}:\nall quiet" if words

          context = Servus.context

          { night: night, correlation_id: context.correlation_id, causation_id: context.causation_id,
            actor: context.actor, attributes: context.attributes }
        end
      end
    end
  end
end
