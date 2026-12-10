# frozen_string_literal: true

module Servus
  module Events
    # What Servus records about an event, apart from its payload.
    #
    # - +id+: this emission's own id
    # - +name+: the event's name
    # - +occurred_at+: when it was emitted
    # - +correlation_id+: shared by every call and event in the chain
    # - +causation_id+: the call that emitted it, or the call or event that
    #   enqueued the job it was emitted in
    # - +actor+, +attributes+: from {Servus.with_context}
    # - +subject+: the payload value the event's {Servus::Event.subject} names
    # - +service+: the name of the service that emitted it, if one did
    #
    # Subscribers get it beside the payload; the payload schema never sees it.
    Metadata = Data.define(:id, :name, :occurred_at, :correlation_id, :causation_id,
                           :actor, :attributes, :subject, :service) do
      # Builds the metadata of an event emitted now, in the current context.
      #
      # @api private
      # @param name [Symbol]
      # @param payload [Hash]
      # @param service [Class, nil]
      # @return [Metadata]
      def self.build(name, payload, service: nil)
        context = Context.current
        new(id: Context.new_id, name: name, occurred_at: Time.now.utc,
            correlation_id: context.correlation_id || Context.new_id,
            causation_id: context.call_id || context.causation_id,
            actor: context.actor, attributes: context.attributes,
            subject: subject_of(name, payload), service: service&.name)
      end

      def self.subject_of(name, payload)
        key = Bus.event_for(name)&.subject
        return unless key && payload.is_a?(Hash)

        payload.key?(key) ? payload[key] : payload[key.to_s]
      end
      private_class_method :subject_of
    end
  end
end
