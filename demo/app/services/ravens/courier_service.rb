# frozen_string_literal: true

# =============================================================================
# Ravens::CourierService — a base class for services that send many ravens
# =============================================================================
#
# Features exercised:
#   - Schema inheritance: a `schema` declared on a base class
#   - Async inheritance: an `async` declaration on a base class
#   - The example forms the spec builders read: an explicit nil example, an
#     array of objects, and examples that live in a shared fragment
#
# -----------------------------------------------------------------------------
# What a subclass inherits
# -----------------------------------------------------------------------------
#
# A subclass that declares no `result` schema uses this one, so every courier
# answers in the same shape. A subclass that declares its own replaces it; the
# other kinds are looked up one by one, which is why Ravens::BroadcastDecree
# can add `arguments` and keep this `result`.
#
# The job classes mirror the services. This class gets
# Ravens::CourierServiceJob, and a subclass's job inherits from it, so the
# queue and priority below apply to every courier that declares none.
module Ravens
  class CourierService < ApplicationService
    schema result: {
      type: "object",
      required: %w[ravens_sent issued_by recipients],
      properties: {
        ravens_sent: { "type" => "integer", "example" => 1 },
        issued_by: { "$ref" => "#/core/$defs/record_id" },
        deliver_at: { "type" => %w[string null], "example" => nil },
        recipients: { "type" => "array", "items" => { "$ref" => "#/houses/$defs/summary" } }
      }
    }

    async do
      queue_as :couriers
      queue_with_priority 2
    end
  end
end
