# frozen_string_literal: true

module Proving
  module Http
    module ReadContext
      # =======================================================================
      # Proving::Http::ReadContext::Service — what the Maester wrote down
      # =======================================================================
      #
      # Features exercised:
      #   - A service with no arguments
      #   - Servus.context read inside a call: who is acting, the chain it
      #     belongs to, and what caused it
      #
      # The Proving::Http controllers call it from a before_action, from an
      # action and from an after_action, and answer with what it saw, so a
      # request spec can tell where config.default_context applies.
      class Service < ApplicationService
        def call
          context = Servus.context

          complete(
            correlation_id: context.correlation_id,
            causation_id: context.causation_id,
            actor: context.actor,
            attributes: context.attributes
          )
        end
      end
    end
  end
end
