# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::HostAssembledEvent — an inferred name, and pass-through
    # ===========================================================================
    #
    # There is no `event_name` here. The name is inferred from the class name,
    # without its namespace: :host_assembled_event, not
    # :proving_async_host_assembled_event. Event names share one registry, so a
    # namespaced Event class can still collide with another of the same
    # demodulized name.
    #
    # Features exercised:
    #   - the inferred name of a namespaced Event class
    #   - `enqueue` with no block: the payload is the service's arguments
    #   - `enqueue` with priority: alone
    class HostAssembledEvent < Servus::Event
      schema payload: {
        type: "object",
        required: %w[house_id message],
        properties: {
          house_id: { "$ref" => "#/core/$defs/record_id" },
          message: { "type" => "string" }
        }
      }

      enqueue SendRaven::Service, priority: 1
    end
  end
end
