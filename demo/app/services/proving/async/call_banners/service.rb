# frozen_string_literal: true

module Proving
  module Async
    module CallBanners
      # =======================================================================
      # Proving::Async::CallBanners::Service — every way a service emits
      # =======================================================================
      #
      # A house calls its banners: its lords send swords to the host. The
      # service itself only counts banners. Everything that follows (feeding
      # the host, sending ravens) is an event's reaction, run in a job.
      #
      # Features exercised:
      #   - `emits` on :complete, :decline and :error!
      #   - the default payload (result.data), a block, and `with:` a method
      #   - `if:` and `unless:`, each as a lambda and as a Symbol
      #   - a decline that emits nothing, because its condition is not met
      #   - an event whose name was set with `event_name`, and one whose name
      #     was inferred from a namespaced class
      #
      # What each outcome emits:
      #
      #   complete                :proving_async_banners_called (always)
      #                           :host_assembled_event (1,000 swords or more)
      #                           :proving_async_quiet_muster (unless proclaimed)
      #   decline, too few swords :proving_async_muster_refused
      #   decline, no such house  nothing: the condition is not met
      #   error!, attainted house :proving_async_muster_forbidden, then raises
      class Service < ApplicationService
        # Fewer swords than this is not a host.
        MINIMUM_SWORDS = 10

        # One banner flies for each hundred swords, or part of a hundred.
        SWORDS_PER_BANNER = 100

        schema(
          arguments: {
            type: "object",
            required: %w[house_id swords],
            properties: {
              house_id: { "$ref" => "#/core/$defs/record_id" },
              swords: { "type" => "integer", "minimum" => 0, "example" => 300 },
              # A muster that is proclaimed is public. One that is not emits
              # :proving_async_quiet_muster as well, for the spymaster.
              proclaimed: { "type" => "boolean", "example" => true }
            }
          },
          result: {
            type: "object",
            required: %w[house_id swords banners],
            properties: {
              house_id: { "$ref" => "#/core/$defs/record_id" },
              swords: { "type" => "integer", "example" => 300 },
              banners: { "type" => "integer", "example" => 3 }
            }
          }
        )

        # The default payload: when it completes it is result.data, as a Hash.
        emits :proving_async_banners_called, on: :complete

        # A lambda condition and a block payload. The block runs in the
        # service instance, so it can read the arguments as well as the
        # result. The event's name was inferred from
        # Proving::Async::HostAssembledEvent: the namespace is dropped.
        emits :host_assembled_event,
              on: :complete,
              if: ->(result) { result.data.swords >= 1_000 } do |result|
          { house_id: house_id, message: "A host of #{result.data.swords} swords has assembled" }
        end

        # A Symbol condition with `unless:`, and `with:` a method.
        emits :proving_async_quiet_muster, on: :complete, unless: :proclaimed?, with: :quiet_payload

        # A decline. `if:` keeps it to the one decline the event is about: a
        # missing house is a decline too, but it is not a refused muster.
        emits :proving_async_muster_refused, on: :decline, if: :short_of_swords?, with: :refusal_payload

        # An `error!`. The event is emitted before the exception leaves the
        # call, so a subscriber hears of it even though the caller gets an
        # exception rather than a response.
        emits :proving_async_muster_forbidden, on: :error! do |result|
          { house_id: house_id, code: result.reason.code.to_s }
        end

        def call
          # A missing house raises RecordNotFound, which ApplicationService's
          # rescue_from turns into a :record_not_found decline.
          house = House.find(house_id)

          error!(:"proving_async.banners_forbidden") if house.attainted?

          if swords < MINIMUM_SWORDS
            decline(:"proving_async.too_few_swords", data: { house: house.name, swords: swords })
          end

          complete(house_id: house.id, swords: swords, banners: swords.fdiv(SWORDS_PER_BANNER).ceil)
        end

        private

        # A missing `proclaimed` counts as proclaimed: secrecy is asked for.
        def proclaimed?(_result)
          proclaimed != false
        end

        def quiet_payload(result)
          { house_id: result.data.house_id }
        end

        def short_of_swords?(result)
          result.reason.matches?(:"proving_async.too_few_swords")
        end

        def refusal_payload(result)
          { house_id: house_id, swords: swords, message: result.reason.message }
        end
      end
    end
  end
end
