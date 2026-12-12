# frozen_string_literal: true

# =============================================================================
# SchemaCatalog — every schema the app declares, as one Hash
# =============================================================================
#
# Features exercised:
#   - Servus::Schema.compile_all: the shared fragments with their refs resolved
#   - Service.schema_types and Service.schema_for(type): a service's compiled
#     schemas, read from outside the service
#
# `rake schemas:export` prints this as JSON, for API documentation or a
# client that wants to validate before it calls.
module SchemaCatalog
  class << self
    def to_h
      { fragments: Servus::Schema.compile_all, services: services.to_h { |service| [service.name, schemas_of(service)] } }
    end

    def services
      Rails.application.eager_load!
      ApplicationService.descendants.select(&:name).sort_by(&:name)
    end

    def schemas_of(service)
      service.schema_types.index_with { |type| service.schema_for(type) }.compact
    end
  end
end
