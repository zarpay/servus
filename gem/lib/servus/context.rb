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
  # +given+ names what {Servus.with_context} set: +:actor+ and the attributes'
  # keys. Those stay as they were set; the rest is what
  # {Servus::Config#default_context} said, and is read again as an event is
  # emitted and as a job is made.
  #
  # @see Servus.with_context
  class Context < Data.define(
    :correlation_id,
    :causation_id,
    :actor,
    :attributes,
    :given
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
          given: Array(values[:given]).map(&:to_sym),
          &
        )
      end

      # Runs the block with +actor+ and +attributes+ added to the current
      # context, sharing one correlation id, and remembers them as given. See
      # {Servus.with_context}.
      #
      # @api private
      # @return [Object] what the block returns
      def enter(correlation_id: nil, **values, &)
        overlay(
          values,
          correlation_id: correlation_id || current.correlation_id || new_id,
          given: current.given | values.keys,
          &
        )
      end

      # Runs the block in the context {Servus::Config#default_context}
      # returns, evaluated inside +receiver+ and laid over the current one.
      # Without one, just runs it. This is where work starts.
      #
      # @api private
      # @param receiver [Object] the controller or job the lambda runs in
      # @param correlation_id [String] used unless the lambda names one
      def with_default(receiver, correlation_id:, &)
        default = Servus.config.default_context
        return yield unless default

        values = receiver.instance_exec(&default).to_h.symbolize_keys.compact

        overlay(
          values.except(:correlation_id, *current.given),
          correlation_id: values[:correlation_id] || correlation_id,
          &
        )
      end

      # Runs the block in the current context with what
      # {Servus::Config#default_context} returns now laid over it, evaluated
      # inside +receiver+. What {Servus.with_context} gave stays as given, a
      # value the lambda returns as +nil+ leaves the current one as it is,
      # and so does the correlation id of work under way. Outside any work it
      # starts no correlation: the event or the job does. Without a default
      # context, just runs the block.
      #
      # An event is emitted and a job is made inside this, so each says who
      # is acting as the application knows it at that moment, which may have
      # changed since the work began.
      #
      # @api private
      # @param receiver [Object] the service, event class or job the lambda runs in
      def refreshed(receiver, &)
        default = Servus.config.default_context
        return yield unless default

        values = receiver.instance_exec(&default).to_h.symbolize_keys.compact

        overlay(
          values.except(:correlation_id, *current.given),
          correlation_id: current.correlation_id || values[:correlation_id],
          &
        )
      end

      # @api private
      # @return [String] a new id, for a call, an event or a correlation
      def new_id
        SecureRandom.uuid
      end

      private

      # Runs the block with +values+ laid over the current context: +:actor+
      # as the actor, every other key as an attribute.
      #
      # @param values [Hash{Symbol => Object}]
      # @param correlation_id [String, nil] the correlation the block runs in
      # @param given [Array<Symbol>] what {Servus.with_context} has set
      def overlay(values, correlation_id:, given: current.given, &)
        within(
          actor: values.fetch(:actor, current.actor),
          attributes: current.attributes.merge(values.except(:actor)),
          correlation_id:,
          given:,
          &
        )
      end
    end

    # @api private
    def initialize(correlation_id: nil, causation_id: nil, actor: nil, attributes: {}, given: [])
      super(
        correlation_id:,
        causation_id:,
        actor:,
        attributes: attributes.transform_keys(&:to_sym).freeze,
        given: given.map(&:to_sym).freeze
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
        'attributes' => attributes.transform_keys(&:to_s),
        'given' => given.map(&:to_s)
      }
    end
  end
end
