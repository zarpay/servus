# frozen_string_literal: true

require 'securerandom'

# Servus namespace
module Servus
  # What a chain of calls shares: one correlation id, the call or event that
  # led here, who is acting, and the application's own attributes.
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
    :call_id,
    :actor,
    :attributes
  )
    KEY = :servus_context
    private_constant :KEY

    # @api private
    def initialize(correlation_id: nil, causation_id: nil, call_id: nil, actor: nil, attributes: {})
      super(
        correlation_id:,
        causation_id:,
        call_id:,
        actor:,
        attributes: attributes.transform_keys(&:to_sym).freeze
      )
    end

    class << self
      # @return [Servus::Context] the context code runs in now
      def current
        ActiveSupport::IsolatedExecutionState[KEY] || EMPTY
      end

      # Runs the block in the current context, changed by +changes+.
      #
      # @api private
      # @return [Object] what the block returns
      def within(**changes)
        previous = ActiveSupport::IsolatedExecutionState[KEY]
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

        values = job_context.transform_keys(&:to_sym)

        within(
          correlation_id: values[:correlation_id],
          causation_id: values[:causation_id],
          call_id: nil,
          actor: values[:actor],
          attributes: (values[:attributes] || {}).transform_keys(&:to_sym),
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

        values = receiver.instance_exec(&default).to_h.symbolize_keys
        values[:correlation_id] ||= correlation_id

        Servus.with_context(**values, &)
      end

      # @api private
      # @return [String] a new id, for a call, an event or a correlation
      def new_id
        SecureRandom.uuid
      end
    end

    # What a job carries: this chain, with the call or event that enqueued
    # the job as its cause.
    #
    # @api private
    # @return [Hash{String => Object}]
    def to_job
      {
        'correlation_id' => correlation_id,
        'causation_id' => call_id || causation_id,
        'actor' => actor,
        'attributes' => attributes.transform_keys(&:to_s)
      }
    end

    EMPTY = new
  end

  # Runs the block with +actor+ and +attributes+ for every service it calls,
  # every event they emit and every job they enqueue. Attributes are merged
  # with the ones around the block; the actor replaces the one around it.
  #
  # Everything in the block shares one correlation id: +correlation_id+ when
  # given (a request id, say), else the one around it, else a new one.
  #
  # The values travel with jobs, so keep them to data ActiveJob can
  # serialize: an id or a GlobalID string, not a record.
  #
  # @param actor [Object, nil] who is acting
  # @param correlation_id [String, nil]
  # @param attributes [Hash] the application's own values
  # @return [Object] what the block returns
  def self.with_context(actor: Context.current.actor, correlation_id: nil, **attributes, &)
    current = Context.current

    Context.within(
      actor: actor,
      attributes: current.attributes.merge(attributes),
      correlation_id: correlation_id || current.correlation_id || Context.new_id,
      &
    )
  end

  # @return [Servus::Context] the context code runs in now
  def self.context
    Context.current
  end
end
