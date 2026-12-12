# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::BannersCalledEvent — every option `enqueue` takes
    # ===========================================================================
    #
    # Emitted by Proving::Async::CallBanners::Service when it completes, with the
    # service's result as its payload.
    #
    # Features exercised:
    #   - `event_name` given, so the name does not come from the class
    #   - `schema payload:` with `$ref`s and additionalProperties: false
    #   - `enqueue` with queue:, priority:, wait:, wait_until:, if: and unless:
    #   - a mapper block that hands a record to the service (as a GlobalID)
    #   - the same service enqueued twice, with different arguments
    class BannersCalledEvent < Servus::Event
      # The Long Night ends on a day the maesters fixed long ago. A `wait_until:`
      # given to `enqueue` is read once, when this class loads, so it has to be
      # a fixed time like this one; a time worked out per event belongs in a
      # router (see app/routers/proving/async/muster_router.rb).
      LONG_NIGHT_ENDS = Time.utc(2300, 12, 21, 6, 0, 0)

      event_name :proving_async_banners_called

      schema payload: {
        type: "object",
        required: %w[house_id swords banners],
        additionalProperties: false,
        properties: {
          house_id: { "$ref" => "#/core/$defs/record_id" },
          swords: { "type" => "integer", "minimum" => 0 },
          banners: { "type" => "integer", "minimum" => 0 }
        }
      }

      # The quartermaster feeds every host. The mapper loads the House, and
      # ActiveJob carries it to the worker as a GlobalID. queue: and priority:
      # here win over the service's own `async` defaults.
      enqueue ProvisionHost::Service, queue: :provisions, priority: 3 do |payload|
        { house: House.find(payload[:house_id]), rations: payload[:swords] * 2 }
      end

      # A large host is news for the capital, five minutes on, unless the
      # house is rebellious, whose ravens the Small Council does not read.
      enqueue SendRaven::Service,
              wait: 5.minutes,
              if: ->(payload) { payload[:swords] >= 500 },
              unless: ->(payload) { House.find(payload[:house_id]).standing == "rebellious" } do |payload|
        { house_id: payload[:house_id], message: "#{payload[:banners]} banners are called" }
      end

      # A great host is sent home when the Long Night ends.
      enqueue SendRaven::Service, wait_until: LONG_NIGHT_ENDS, if: ->(payload) { payload[:banners] >= 10 } do |payload|
        { house_id: payload[:house_id], message: "The Long Night is over. Go home." }
      end
    end
  end
end
