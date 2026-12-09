# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::SummonsController — handling a response the action already has
  # ===========================================================================
  #
  # Features exercised:
  #   - Response#then, chaining two services
  #   - handle_response, the handlers of call_service for a response in hand
  #
  # ---------------------------------------------------------------------------
  # When call_service is not the one calling
  # ---------------------------------------------------------------------------
  #
  # `call_service` calls one service. Here the response comes from a chain:
  # `then` runs its block only after a success and passes a failure straight
  # through, so the maester is not summoned to a house whose records could not
  # be consulted.
  #
  # `handle_response` takes it from there. It is what `call_service` does with
  # the response it gets: the same handlers, the same raise for a failure
  # nothing handles, which ApiController answers.
  class SummonsController < ApiController
    # POST /citadel/houses/:house_id/summons
    def create
      handle_response(summons) do |on|
        # SummonMaester succeeds with no data, so there is nothing to render.
        on.success { head :accepted }
      end
    end

    private

    def summons
      Citadel::ConsultRecords::Service
        .call(house_id: params[:house_id].to_i)
        .then { |records| Citadel::SummonMaester::Service.call(house: records.house.name) }
    end
  end
end
