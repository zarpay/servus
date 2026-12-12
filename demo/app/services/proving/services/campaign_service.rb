# frozen_string_literal: true

module Proving
  module Services
    # =========================================================================
    # Proving::Services::CampaignService — an abstract base for a campaign
    # =========================================================================
    #
    # Features exercised:
    #   - An arguments schema inherited by a subclass that declares none
    #     (Proving::Services::MusterHost::Service)
    #   - An arguments schema replaced by a subclass that declares its own
    #     (Proving::Services::LaySiege::Service), which then takes only what
    #     its own schema lists
    #   - Static defaults in the schema, including a mutable `[]` and `{}`
    #     that each call gets a copy of
    #   - `lazily` declared here and inherited by both subclasses
    #
    # ---------------------------------------------------------------------------
    # What every campaign takes
    # ---------------------------------------------------------------------------
    #
    #   house    the House that calls its banners, or its id
    #   banners  the houses sworn to it, by name. Defaults to [].
    #   orders   free-form orders for the host. Defaults to {}.
    #   season   defaults to "summer"
    #
    # A default is written once, in the schema, and copied into each call:
    # a service that appends to `banners` changes its own array, never the
    # next call's. A default that has to be worked out when the service runs,
    # such as a date, cannot go here; it goes in `call`.
    class CampaignService < ApplicationService
      SEASONS = %w[spring summer autumn winter].freeze

      schema arguments: {
        type: "object",
        required: %w[house],
        properties: {
          house: { "type" => %w[integer object], "description" => "A House, or its id" },
          banners: { "type" => "array", "items" => { "type" => "string" }, "default" => [] },
          orders: { "type" => "object", "default" => {} },
          season: { "type" => "string", "enum" => SEASONS, "default" => "summer" }
        }
      }

      lazily :house, finds: House

      # A nil house has no id to look up. `lazily` raises its own error for
      # that, which every campaign answers like a missing record.
      rescue_from Servus::Extensions::Lazily::Errors::NotFoundError, use: :record_not_found
    end
  end
end
