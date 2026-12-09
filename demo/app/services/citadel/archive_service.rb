# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::ArchiveService — an abstract base that shares a schema
  # ===========================================================================
  #
  # Features exercised:
  #   - Schemas inherited by subclasses
  #   - `schema` called once per kind, rather than once with every kind
  #   - `lazily` and `rescue_from` inherited along with them
  #   - A `rescue_from` of its own, added to the ones it inherits
  #
  # ---------------------------------------------------------------------------
  # What is inherited
  # ---------------------------------------------------------------------------
  #
  # Every service that reads the archive takes a house and answers with the
  # house's name. Declared here, both schemas reach each subclass, and a
  # subclass that needs a different result declares only that:
  #
  #   Citadel::CountRavens::Service     inherits both schemas as they are
  #   Citadel::AssessStanding::Service  inherits the arguments, replaces the result
  #
  # A subclass's `schema result:` replaces the inherited result whole. It is
  # not merged with it.
  #
  # The rescue_from declarations of ApplicationService are inherited too, so
  # a house that is not there is a :record_not_found failure in every
  # subclass.
  #
  # ---------------------------------------------------------------------------
  # A nil house
  # ---------------------------------------------------------------------------
  #
  # `lazily` has no id to look up when the argument is nil, so it raises its
  # own NotFoundError before ActiveRecord is asked anything. The archive maps
  # that to the same failure. The declaration comes after `lazily` because
  # the extension, and with it the error class, loads with ActiveRecord.
  class ArchiveService < ApplicationService
    schema arguments: {
      type: "object",
      required: %w[house],
      properties: {
        house: { "description" => "A House or its id" }
      }
    }

    schema result: {
      type: "object",
      required: %w[house],
      properties: {
        house: { "type" => "string", "example" => "Stark" }
      }
    }

    lazily :house, finds: House

    rescue_from Servus::Extensions::Lazily::Errors::NotFoundError, use: :record_not_found

    def initialize(house:)
      @house = house
    end
  end
end
