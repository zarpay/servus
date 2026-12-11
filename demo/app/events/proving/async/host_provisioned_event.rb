# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::HostProvisionedEvent — the second link of a chain
    # ===========================================================================
    #
    # Emitted by ProvisionHost::Service, which a job runs. Its reaction is a
    # third job, so one call of CallBanners leads to:
    #
    #   CallBanners call → :proving_async_banners_called
    #     → ProvisionHost job → ProvisionHost call → :proving_async_host_provisioned
    #       → SendRaven job → SendRaven call
    #
    # spec/proving/async/causation_tree_spec.rb rebuilds that tree from the ids.
    class HostProvisionedEvent < Servus::Event
      event_name :proving_async_host_provisioned

      schema payload: {
        type: "object",
        required: %w[house_id rations raven_id],
        properties: {
          house_id: { "$ref" => "#/core/$defs/record_id" },
          rations: { "type" => "integer" },
          raven_id: { "$ref" => "#/core/$defs/record_id" }
        }
      }

      enqueue SendRaven::Service do |payload|
        { house_id: payload[:house_id], message: "#{payload[:rations]} rations are on the road" }
      end
    end
  end
end
