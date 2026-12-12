# frozen_string_literal: true

module Proving
  module Services
    module RollCall
      # =======================================================================
      # Proving::Services::RollCall::Service — every house answers the roll
      # =======================================================================
      #
      # Features exercised:
      #   - `stream do |out|`: a completed call whose data is a Servus::Stream, read
      #     after `call` has returned
      #   - A `stream` schema with a `$ref` into a shared fragment, and
      #     `stream_validation :all`, so every value is checked
      #   - `decline` in the middle of a stream: the values before it were read,
      #     and the reason is on `stream.reason`
      #   - `lazily` with `by:` and `optional: true` over an Array of names
      #
      # ---------------------------------------------------------------------------
      # The roll
      # ---------------------------------------------------------------------------
      #
      # Every house named in `houses`, or every house when none are named, in
      # order of name. An attainted house does not answer: the roll stops
      # there with proving_services.roll_call.deserter.
      class Service < ApplicationService
        schema(
          arguments: {
            type: "object",
            properties: {
              houses: { "type" => %w[array null], "items" => { "type" => "string" } }
            }
          },
          stream: {
            type: "object",
            required: %w[house standing swords],
            properties: {
              house: { "type" => "string" },
              standing: { "$ref" => "#/houses/$defs/standing" },
              swords: { "type" => "integer", "minimum" => 0 }
            }
          }
        )

        stream_validation :all

        lazily :houses, finds: House, by: :name, optional: true

        SWORDS = { "loyal" => 500, "neutral" => 100, "rebellious" => 0 }.freeze

        def call
          stream do |out|
            (houses || House.all).order(:name).each do |house|
              decline(:"proving_services.roll_call.deserter", data: { house: house.name }) if house.attainted?

              out << { house: house.name, standing: house.standing, swords: SWORDS.fetch(house.standing) }
            end
          end
        end
      end
    end
  end
end
