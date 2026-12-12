# frozen_string_literal: true

module Proving
  module Http
    # =========================================================================
    # Proving::Http::ContextController — where config.default_context applies
    # =========================================================================
    #
    # Features exercised:
    #   - config.default_context around the action: the acting house from
    #     Current, the request id as the correlation id
    #   - A service called from a before_action, an around_action and an
    #     after_action, which run outside it
    #   - before_action order: ApiController's runs first and sets Current
    #
    # Each callback calls Proving::Http::ReadContext::Service and keeps what it
    # saw. The action renders the before and around readings with its own;
    # the after_action, which runs once the body is rendered, puts its
    # reading in headers.
    class ContextController < ApiController
      before_action { @before = call_service(Proving::Http::ReadContext::Service) }
      around_action :read_context_around
      after_action :read_context_after

      # GET /proving/http/context
      def show
        during = call_service(Proving::Http::ReadContext::Service)

        render json: { before: @before.to_h, around: @around.to_h, during: during.to_h,
                       request_id: request.request_id }
      end

      private

      def read_context_around
        @around = call_service(Proving::Http::ReadContext::Service)
        yield
      end

      def read_context_after
        after = call_service(Proving::Http::ReadContext::Service)

        response.headers["X-After-Correlation-Id"] = after.correlation_id.to_s
        response.headers["X-After-Actor"]          = after.actor.to_s
      end
    end
  end
end
