# frozen_string_literal: true

# =============================================================================
# Ravens::BroadcastDecree — one house sends a decree to every other house
# =============================================================================
#
# Features exercised:
#   - .set(...).call_async from inside a service, with each scheduling
#     option: queue: and priority:, wait_until:, and wait:
#   - emits ..., if: and unless: naming a method (a Symbol)
#   - emits ..., unless: with a lambda
#   - emits ..., on: :failure with the default payload (the error)
#   - A result schema and async settings inherited from Ravens::CourierService
#   - `examples` (a list) in a schema, and a $ref whose target has an example
#
# -----------------------------------------------------------------------------
# Fanning out
# -----------------------------------------------------------------------------
#
# The service does not send a raven itself. It enqueues one
# Ravens::DispatchMessage job per house, so a single unreachable castle fails
# one job and leaves the rest alone.
#
# `call_async` takes only the service's own arguments. Scheduling for one
# call goes through `set`, the way ActiveJob's `set(...).perform_later` does,
# and wins over the defaults the service's `async` block declares.
#
# -----------------------------------------------------------------------------
# Conditions
# -----------------------------------------------------------------------------
#
# A Symbol condition names a method on the service, which is given the result.
# A lambda is run on the service instance and given the result too.
#
# `emits :decree_unheard_event, on: :failure` builds no payload: on a failure
# the default payload is the error, which reaches the event as
# `{ code:, kind:, message:, data: }`.
module Ravens
  module BroadcastDecree
    class Service < Ravens::CourierService
      schema arguments: {
        type: "object",
        required: %w[house_id message],
        properties: {
          house_id: { "$ref" => "#/core/$defs/record_id" },
          message: { "type" => "string", "examples" => ["The king is dead", "Long live the king"] },
          urgent: { "type" => "boolean", "example" => false },
          deliver_at: { "$ref" => "#/core/$defs/timestamp" }
        }
      }

      emits :decree_broadcast_event, on: :success, unless: :scheduled?
      emits :urgent_decree_event, on: :success, if: :urgent?
      emits :decree_unheard_event, on: :failure, unless: ->(result) { result.error.matches?(:record_not_found) }

      def initialize(house_id:, message:, urgent: false, deliver_at: nil)
        @house_id = house_id
        @message = message
        @urgent = urgent
        @deliver_at = deliver_at
      end

      def call
        failure(:"ravens.no_recipients") if recipients.empty?

        recipients.each { |house| send_raven_to(house) }

        success(
          ravens_sent: recipients.size,
          issued_by: issuer.id,
          urgent: @urgent,
          deliver_at: @deliver_at,
          recipients: summaries
        )
      end

      private

      def issuer
        @issuer ||= House.find(@house_id)
      end

      def recipients
        @recipients ||= House.where(attainted: false).where.not(id: issuer.id).to_a
      end

      def send_raven_to(house)
        Ravens::DispatchMessage::Service.set(**scheduling).call_async(house_id: house.id, message: @message)
      end

      def scheduling
        return { queue: :urgent_ravens, priority: 0 } if @urgent
        return { wait_until: Time.iso8601(@deliver_at) } if @deliver_at

        { wait: 1.minute, priority: 20 }
      end

      def summaries
        recipients.map { |house| { id: house.id, name: house.name, standing: house.standing } }
      end

      def urgent?(_result)
        @urgent
      end

      def scheduled?(_result)
        @deliver_at.present?
      end
    end
  end
end
