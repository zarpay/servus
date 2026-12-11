# frozen_string_literal: true

module Proving
  module Tooling
    # =========================================================================
    # Proving::Tooling::ProclamationReadEvent — an event in a namespace
    # =========================================================================
    #
    # Features exercised:
    #   - An Event class two modules deep under config.events_dir, loaded by
    #     the railtie at boot and again after each reload in development
    #   - The event name inferred from the class name, namespace dropped:
    #     :proclamation_read_event
    #   - An entry in Servus.manifest, emitted_by the Herald
    #
    # Nothing reacts to it: it exists to be logged, instrumented and listed.
    class ProclamationReadEvent < Servus::Event
      schema payload: {
        type: "object",
        required: %w[vault_id proclamation],
        properties: {
          vault_id: { "$ref" => "#/core/$defs/record_id" },
          proclamation: { "type" => "string" }
        }
      }
    end
  end
end
