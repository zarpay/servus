# frozen_string_literal: true

require 'securerandom'

module Servus
  # What a chain of calls shares: one correlation id, who is acting, and the
  # application's own attributes. +causation_id+ is the id of what is running
  # now: the current service call, or the call or event that enqueued the
  # current job.
  #
  # The first service call outside any context starts one with a new
  # correlation id, and the calls and events it leads to share it. A job that
  # +call_async+ or an event enqueues carries the context, and runs its
  # service in it again.
  #
  # @see Servus.with_context
  class Context < Data.define(
    :correlation_id,
    :causation_id,
    :actor,
    :attributes
  )
    KEY = :servus_context
    private_constant :KEY

    class << self
      # @return [Servus::Context] the context code runs in now
      def current
        ActiveSupport::IsolatedExecutionState[KEY] || empty
      end

      # @return [Servus::Context] the context with nothing set
      def empty
        @empty ||= new
      end

      # Runs the block in the current context, changed by +changes+.
      #
      # @api private
      # @return [Object] what the block returns
      def within(**changes)
        previous                                   = ActiveSupport::IsolatedExecutionState[KEY]
        ActiveSupport::IsolatedExecutionState[KEY] = current.with(**changes)
        yield
      ensure
        ActiveSupport::IsolatedExecutionState[KEY] = previous
      end

      # Runs the block in the context a job carried (see {#to_job}).
      #
      # @api private
      def restore(job_context, &)
        return yield if job_context.nil?

        values = job_context.to_h.symbolize_keys

        within(
          correlation_id: values[:correlation_id],
          causation_id: values[:causation_id],
          actor: values[:actor],
          attributes: (values[:attributes] || {}).to_h.symbolize_keys,
          &
        )
      end

      # Runs the block with +actor+ and +attributes+ added to the current
      # context, sharing one correlation id. See {Servus.with_context}.
      #
      # @api private
      # @return [Object] what the block returns
      def enter(actor: current.actor, correlation_id: nil, **attributes, &)
        within(
          actor: actor,
          attributes: current.attributes.merge(attributes),
          correlation_id: correlation_id || current.correlation_id || new_id,
          &
        )
      end

      # Runs the block in the context {Servus::Config#default_context}
      # returns, evaluated inside +receiver+. Without one, just runs it.
      #
      # @api private
      # @param receiver [Object] the controller or job the lambda runs in
      # @param correlation_id [String] used unless the lambda names one
      def with_default(receiver, correlation_id:, &)
        default = Servus.config.default_context
        return yield unless default

        values                    = receiver.instance_exec(&default).to_h.symbolize_keys
        values[:correlation_id] ||= correlation_id

        enter(**values, &)
      end

      # Runs the block in the current context with what
      # {Servus::Config#live_context} returns now laid over it, evaluated
      # inside +receiver+. A value the lambda returns as +nil+ leaves the
      # current one as it is. Without a live context, just runs the block.
      #
      # An event is emitted and a job is made inside this, so each says who
      # is acting as the application knows it at that moment, which may have
      # changed since the work began.
      #
      # @api private
      # @param receiver [Object] the service, event class or job the lambda runs in
      def live(receiver, &)
        live = Servus.config.live_context
        return yield unless live

        enter(**receiver.instance_exec(&live).to_h.symbolize_keys.compact, &)
      end

      # @api private
      # @return [String] a new id, for a call, an event or a correlation
      def new_id
        SecureRandom.uuid
      end
    end

    # @api private
    def initialize(correlation_id: nil, causation_id: nil, actor: nil, attributes: {})
      super(
        correlation_id:,
        causation_id:,
        actor:,
        attributes: attributes.transform_keys(&:to_sym).freeze
      )
    end

    # What a job carries: this chain, with what enqueued the job as its cause.
    #
    # @api private
    # @return [Hash{String => Object}]
    def to_job
      {
        'correlation_id' => correlation_id,
        'causation_id' => causation_id,
        'actor' => actor,
        'attributes' => attributes.transform_keys(&:to_s)
      }
    end
  end
end
