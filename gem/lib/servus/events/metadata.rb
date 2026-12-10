# frozen_string_literal: true

module Servus
  module Events
    # What Servus records about an event, beside its payload. Subscribers get
    # it with the payload; the payload schema never sees it.
    class Metadata < Data.define(
      :id,
      :name,
      :occurred_at,
      :correlation_id,
      :causation_id,
      :actor,
      :attributes,
      :service
    )
      class << self
        # Builds the metadata of an event emitted now, in the current context.
        #
        # - +causation_id+ is the call that emitted the event, or, outside a
        #   call, the call or event that enqueued the job it runs in.
        # - +service+ is the name of the emitting service, if a service emitted it.
        #
        # @api private
        # @param name [Symbol]
        # @param service [Class, nil]
        # @return [Metadata]
        def build(name, service: nil)
          context = Context.current

          new(
            id: Context.new_id,
            name: name,
            occurred_at: Time.now.utc,
            correlation_id: context.correlation_id || Context.new_id,
            causation_id: context.causation_id,
            actor: context.actor,
            attributes: context.attributes,
            service: service&.name
          )
        end
      end
    end
  end
end
