# frozen_string_literal: true

module Citadel
  module CountRavens
    # =========================================================================
    # Citadel::CountRavens::Service — a service that declares nothing
    # =========================================================================
    #
    # Features exercised:
    #   - Arguments and result schemas, both inherited
    #   - An inherited lazy resolver, reading the `house` the schema sets
    #   - A result with a key its schema does not name
    #
    # Everything but `call` comes from Citadel::ArchiveService. The inherited
    # result schema requires `house` and says nothing of `ravens`, and a JSON
    # Schema allows what it does not forbid, so the extra key passes.
    class Service < ArchiveService
      def call
        complete(house: house.name, ravens: house.ravens.count)
      end
    end
  end
end
