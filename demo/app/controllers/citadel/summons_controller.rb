# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::SummonsController — two services, one after the other
  # ===========================================================================
  #
  # Features exercised:
  #   - call_service without a block, returning the data of a completed call
  #   - Calling a second service only after the first completes
  #
  # ---------------------------------------------------------------------------
  # One call_service per action
  # ---------------------------------------------------------------------------
  #
  # The maester is not summoned to a house whose records could not be
  # consulted. Without a block, `call_service` returns the data of a completed call
  # and raises Servus::Error for a decline, which ApiController answers; so
  # the second call only happens after the first completed.
  class SummonsController < ApiController
    # POST /citadel/houses/:house_id/summons
    def create
      records = call_service(Citadel::ConsultRecords::Service, house_id: params[:house_id].to_i)

      call_service(Citadel::SummonMaester::Service, house: records.house.name) do |on|
        # SummonMaester completes with no data, so there is nothing to render.
        on.complete { head :accepted }
      end
    end
  end
end
