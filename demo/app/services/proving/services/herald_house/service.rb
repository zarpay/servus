# frozen_string_literal: true

module Proving
  module Services
    module HeraldHouse
      # =======================================================================
      # Proving::Services::HeraldHouse::Service — announce a house at court
      # =======================================================================
      #
      # Features exercised:
      #   - An arguments schema that is a `$ref` to a shared fragment as a
      #     whole (`#/houses/$defs/summary`): the fragment's properties are the
      #     service's arguments, and its `required` list applies
      #   - A method of the service's own named like an argument (`name`):
      #     Servus keeps it and defines no reader, so `@name` holds the value
      #   - A result schema with draft-07 `if`/`then`/`else`
      #   - `error!` for a broken invariant
      #   - A catch-all `rescue_from StandardError` with a block, and what it
      #     does not catch: invalid arguments and an invalid result
      #
      # ---------------------------------------------------------------------------
      # The announcement
      # ---------------------------------------------------------------------------
      #
      # The herald is handed a house summary, the same shape the app uses in
      # events (`id`, `name`, `standing`). A rebellious house is announced with
      # a warning, and the result schema holds the service to it: when
      # `standing` is "rebellious" a `warning` is required, otherwise a
      # `warning` is not allowed.
      class Service < ApplicationService
        schema(
          arguments: { "$ref" => "#/houses/$defs/summary" },
          result: {
            type: "object",
            required: %w[announcement standing],
            properties: {
              announcement: { "type" => "string" },
              standing: { "$ref" => "#/houses/$defs/standing" },
              warning: { "type" => "string" }
            },
            if: { properties: { standing: { const: "rebellious" } } },
            then: { required: %w[warning] },
            else: { not: { required: %w[warning] } }
          }
        )

        # Whatever else goes wrong, the court hears that the herald lost his
        # voice. The exception is kept on `reason.cause`.
        #
        # This is the catch-all a base class is tempted to write. It does not
        # see arguments that break the schema (they raise before `call` runs)
        # or a result that breaks it (checked after `call` returns).
        rescue_from StandardError do |exception|
          decline(:"proving_services.herald.voice_lost", data: { exception: exception.class.name })
        end

        def call
          error!(:"proving_services.herald.false_herald") unless House.exists?(id: id, name: @name)

          announcement = "#{name}, of standing #{standing}"
          return complete(announcement: announcement, standing: standing) unless standing == "rebellious"

          complete(announcement: announcement, standing: standing, warning: "Guards, watch the doors")
        end

        private

        # The argument `name` would have a reader of the same name. This
        # method is the service's own, so Servus keeps it.
        def name
          "House #{@name}"
        end
      end
    end
  end
end
