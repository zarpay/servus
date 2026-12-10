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
    # - +outcome+: +:success+, +:failure+ or +:exception+
    # - +response+: the {Servus::Response}, unless it raised
    # - +code+, +kind+: the failure's, for a failure
    # - +duration_ms+: how long the call took
    # - +db_queries+, +db_cached_queries+, +db_runtime_ms+: the database work
    #   done during the call, its nested calls included. Only with
    #   ActiveRecord, which counts them for Rails' own request log line.
    #
    # +stream.servus+ carries +service+, +written+ and +error+.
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

      # @param service_class [Class]
      def instrument_stream(service_class, &)
        ActiveSupport::Notifications.instrument('stream.servus', { service: service_class }, &)
      end

      private

      def publish_call(payload)
        started_at     = now
        queries_before = database_counters

        ActiveSupport::Notifications.instrument('call.servus', payload) do
          yield.tap { |response| payload.merge!(outcome_of(response)) }
        ensure
          payload[:duration_ms] = ((now - started_at) * 1000).round(3)
          payload.merge!(database_work_since(queries_before)) if queries_before
        end
      end

      def outcome_of(response)
        {
          response: response,
          outcome: response.success? ? :success : :failure,
          code: response.error&.code,
          kind: response.error&.kind
        }
      end

      # ActiveRecord's per-thread query counters, or nil without ActiveRecord.
      def database_counters
        return unless defined?(ActiveRecord::RuntimeRegistry)

        stats = ActiveRecord::RuntimeRegistry.stats
        [stats.queries_count, stats.cached_queries_count, stats.sql_runtime]
      end

      # Rails resets its SQL runtime while rendering, so no figure goes below zero.
      def database_work_since(before)
        queries, cached, runtime = database_counters.zip(before).map { |now, was| [now - was, 0].max }

        { db_queries: queries, db_cached_queries: cached, db_runtime_ms: runtime.round(3) }
      end

      def now
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
