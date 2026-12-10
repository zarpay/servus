# frozen_string_literal: true

module Proving
  module Tooling
    # =========================================================================
    # Proving::Tooling::PurseWeightGuard — plain values, a default, two keys
    # =========================================================================
    #
    # Features exercised:
    #   - Integer arguments, one of them with a schema `default`
    #   - A failure whose data fills two placeholders of the catalog message
    #   - `passes?` and `enforce!` on the same guard
    #
    # `needed` defaults to 1: a purse must hold at least one dragon unless the
    # caller asks for more. The default is applied when the guard is built,
    # after its arguments are checked, so leaving it out is not an error.
    class PurseWeightGuard < Servus::Guard
      schema arguments: {
        type: "object",
        required: %w[held],
        properties: {
          held: { "type" => "integer" },
          needed: { "type" => "integer", "minimum" => 0, "default" => 1 }
        }
      }

      def verify
        return if held >= needed

        failure(:"proving.tooling.purse_too_light", data: { held: held, needed: needed })
      end
    end
  end
end
