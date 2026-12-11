# frozen_string_literal: true

module Servus
  module Support
    # Publishes Servus's notifications.
    #
    # +call.servus+, for every service call, carries:
    #
    # - +service+: the service class
    # - +args+: the arguments, filtered by +config.log_filter_parameters+
    # - +id+: this call
    # - +causation_id+: what started it: the call it was made in, or the call
    #   or event that enqueued its job
    # - +correlation_id+: shared by every call and event in the chain
    # - +outcome+: +:complete+, +:decline+ or +:exception+
    # - +response+: the {Servus::Response}, unless it raised
    # - +code+, +kind+: the reason's, for a decline
    # - +duration_ms+: how long the call took
    # - +db_queries+, +db_cached_queries+, +db_runtime_ms+: the database work
    #   done during the call, its nested calls included. Only with
    #   ActiveRecord, which counts them for Rails' own request log line.
    #
    # +stream.servus+ carries +service+, +written+ and +reason+.
    #
    # @api private
    module Instrumentation
      extend self

      # Runs a service call as a new call in the context, and publishes it.
      #
      # @param service_class [Class]
      # @param args [Hash]
      # @yieldreturn [Servus::Response]
      # @return [Servus::Response]
      def instrument_call(service_class, args, &)
        parent         = Context.current
        id             = Context.new_id
        correlation_id = parent.correlation_id || Context.new_id

        payload = {
          service: service_class,
          args: Logger.log_parameters(args),
          id: id,
          causation_id: parent.causation_id,
          correlation_id: correlation_id,
          outcome: :exception
        }

        Context.within(causation_id: id, correlation_id:) { publish_call(payload, &) }
      end

      # Publishes a stream's +stream.servus+ notification. The block gets the
      # payload and adds +written+ and +reason+ to it when the stream ends.
      #
      # @param service_class [Class]
      # @yieldparam payload [Hash]
      # @return [Object] what the block returns
      def instrument_stream(service_class, &)
        ActiveSupport::Notifications.instrument('stream.servus', { service: service_class }, &)
      end

      private

      # Runs the call inside the notification, and fills in the payload as it
      # ends. The +ensure+ means a call that raises still gets its timings.
      def publish_call(payload)
        started_at     = now
        queries_before = database_counters

        ActiveSupport::Notifications.instrument('call.servus', payload) do
          response = yield
          payload.merge!(outcome_of(response))
          response
        ensure
          payload[:duration_ms] = ((now - started_at) * 1000).round(3)
          payload.merge!(database_work_since(queries_before)) if queries_before
        end
      end

      def outcome_of(response)
        {
          response: response,
          outcome: response.completed? ? :complete : :decline,
          code: response.reason&.code,
          kind: response.reason&.kind
        }
      end

      # ActiveRecord's per-thread query counters, as
      # +[queries, cached queries, SQL runtime in ms]+, or nil without
      # ActiveRecord.
      #
      # Rails 8.1 keeps the counters on the registry's +stats+ object, and
      # Rails 8.0 on the registry itself.
      def database_counters
        return unless defined?(ActiveRecord::RuntimeRegistry)

        registry = ActiveRecord::RuntimeRegistry
        counters = registry.respond_to?(:stats) ? registry.stats : registry

        [counters.queries_count, counters.cached_queries_count, counters.sql_runtime]
      end

      # The database work done since +before+ was read. Rails resets its SQL
      # runtime while rendering, so a difference can come out negative: each
      # figure is kept at zero or above.
      def database_work_since(before)
        queries_before, cached_before, runtime_before = before
        queries_now, cached_now, runtime_now          = database_counters

        {
          db_queries: [queries_now - queries_before, 0].max,
          db_cached_queries: [cached_now - cached_before, 0].max,
          db_runtime_ms: [runtime_now - runtime_before, 0].max.round(3)
        }
      end

      # A clock that only moves forward, for measuring durations.
      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
