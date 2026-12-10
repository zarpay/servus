# frozen_string_literal: true

require 'securerandom'

# Servus's context: {Servus.with_context} and {Servus.context}.
module Servus
  # What the current chain of calls shares: one correlation id, the call or
  # event that led here, who is acting, and the application's own attributes.
  #
  # Every service call runs in a context. The first call with none starts one
  # with a new correlation id; the calls and events it leads to share it. A
  # job that +call_async+ or an event handler enqueues carries the context,
  # and the service it runs is called in it again.
  #
  # The actor and attributes are plain JSON data, so they survive the job.
  #
  # @example In a controller
  #   around_action do |_, action|
  #     Servus.with_context(actor: current_user&.to_global_id&.to_s, &action)
  #   end
  #
  # @see Servus.with_context
  class Context
    KEY = :servus_context
    private_constant :KEY

    # @return [String, nil] shared by every call and event in the chain
    attr_reader :correlation_id

    # @return [String, nil] the id of the call or event that enqueued the job this runs in
    attr_reader :causation_id

    # @return [String, nil] the id of the call running now
    attr_reader :call_id

    # @return [Object, nil] who is acting: plain JSON data the application chooses
    attr_reader :actor

    # @return [Hash{Symbol => Object}] the application's own attributes
    attr_reader :attributes

    # @api private
    def initialize(correlation_id: nil, causation_id: nil, call_id: nil, actor: nil, attributes: {})
      @correlation_id = correlation_id
      @causation_id = causation_id
      @call_id = call_id
      @actor = actor
      @attributes = attributes.transform_keys(&:to_sym).freeze
      freeze
    end

    class << self
      # @return [Servus::Context] the context code runs in now
      def current
        ActiveSupport::IsolatedExecutionState[KEY] || EMPTY
      end

      # Runs the block in this context changed by +changes+.
      #
      # @api private
      # @return [Object] what the block returns
      def with(**changes)
        previous = ActiveSupport::IsolatedExecutionState[KEY]
        ActiveSupport::IsolatedExecutionState[KEY] = current.merge(**changes)
        yield
      ensure
        ActiveSupport::IsolatedExecutionState[KEY] = previous
      end

      # Runs the block in a context read back from {#to_job}.
      #
      # @api private
      # @param data [Hash, nil]
      def restore(data, &)
        return yield if data.nil?

        data = data.transform_keys(&:to_sym)
        with(correlation_id: data[:correlation_id], causation_id: data[:causation_id], call_id: nil,
             actor: data[:actor], attributes: data[:attributes] || {}, &)
      end

      # Runs the block in the context {Servus::Config#default_context} returns,
      # evaluated inside +receiver+, or as it is when none is configured.
      #
      # @api private
      # @param receiver [Object] the controller or job the lambda runs in
      # @param correlation_id [String] used unless the lambda names one
      def with_default(receiver, correlation_id:, &)
        default = Servus.config.default_context
        return yield unless default

        attributes = receiver.instance_exec(&default).to_h.symbolize_keys
        attributes[:correlation_id] ||= correlation_id
        Servus.with_context(**attributes, &)
      end

      # A new id, for a call, an event or a correlation.
      #
      # @api private
      # @return [String]
      def new_id
        SecureRandom.uuid
      end
    end

    # @api private
    # @return [Servus::Context]
    def merge(**changes)
      self.class.new(**to_h, **changes)
    end

    # @return [Hash]
    def to_h
      { correlation_id:, causation_id:, call_id:, actor:, attributes: }
    end

    # What a job carries: the chain it belongs to, with the call or event
    # that enqueued it as its cause.
    #
    # @api private
    # @return [Hash{String => Object}]
    def to_job
      { 'correlation_id' => correlation_id, 'causation_id' => call_id || causation_id,
        'actor' => actor, 'attributes' => attributes.transform_keys(&:to_s) }
    end

    EMPTY = new
  end

  class << self
    # Runs the block with +actor+ and +attributes+ in the context of every
    # service it calls, every event they emit and every job they enqueue.
    # Values given here replace the ones around it; attributes are merged.
    #
    # Everything in the block shares one correlation id: +correlation_id+ when
    # given (a request id, say), else the one around it, else a new one.
    #
    # @param actor [Object] who is acting, as plain JSON data (an id, a GlobalID string)
    # @param correlation_id [String, nil]
    # @param attributes [Hash] the application's own values, as plain JSON data
    # @return [Object] what the block returns
    # @raise [ArgumentError] for a value that is not plain JSON data
    def with_context(actor: Context.current.actor, correlation_id: nil, **attributes, &)
      raise ArgumentError, 'with_context takes a block' unless block_given?

      verify_plain!(actor: actor, correlation_id: correlation_id, attributes: attributes)
      current = Context.current
      Context.with(actor: actor, attributes: current.attributes.merge(attributes),
                   correlation_id: correlation_id || current.correlation_id || Context.new_id, &)
    end

    # @return [Servus::Context] the context code runs in now
    def context
      Context.current
    end

    private

    def verify_plain!(values)
      path, value = Support::Plain.offense(values)
      return unless path

      raise ArgumentError, "Servus.with_context takes plain JSON data; #{path} is #{value.class}: #{value.inspect}"
    end
  end
end
