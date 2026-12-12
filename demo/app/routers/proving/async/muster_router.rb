# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::MusterRouter — a router whose answer depends on the order
    # ===========================================================================
    #
    # When banners are called, the host musters at the next dawn. The time is
    # worked out when the event fires, which an Event class's `enqueue` cannot
    # do (its `wait_until:` is read when the class loads), so a router does it.
    #
    # The router also asks for the quartermaster, with the same arguments as
    # BannersCalledEvent's own `enqueue`, on its own queue. The Bus keeps one
    # job per service and arguments, and the first router in `config.routers`
    # wins: put this router first and the job goes on :muster_provisions; put
    # ClassRouter first and it goes on :provisions.
    #
    # The app does not list this router in config/initializers/servus.rb. The
    # specs that prove it (spec/proving/async/routers_spec.rb) set
    # `Servus.config.routers` around each example, in both orders.
    class MusterRouter < Servus::Events::Router
      # The hour of the muster, after dawn.
      MUSTER_HOUR = 6

      # @param event_name [Symbol]
      # @param payload [Hash]
      # @param _metadata [Servus::Events::Metadata]
      # @return [Array<Servus::Events::Invocation>]
      def resolve(event_name, payload, _metadata)
        return [] unless event_name == :proving_async_banners_called

        house = House.find(payload[:house_id])

        [
          Servus::Events::Invocation.new(
            service: SendRaven::Service,
            params: { house_id: house.id, message: "Muster at dawn" },
            options: { wait_until: next_dawn, priority: 2 }
          ),
          Servus::Events::Invocation.new(
            service: ProvisionHost::Service,
            params: { house: house, rations: payload[:swords] * 2 },
            options: { queue: :muster_provisions }
          )
        ]
      end

      private

      def next_dawn
        Time.current.tomorrow.beginning_of_day + MUSTER_HOUR.hours
      end
    end
  end
end
