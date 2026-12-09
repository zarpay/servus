# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::SummonsController — two services, one after the other
  # ===========================================================================
  #
  # Features exercised:
  #   - call_service without a block, returning the data of a success
  #   - Calling a second service only after the first succeeds
  #
  # ---------------------------------------------------------------------------
  # One call_service per action
  # ---------------------------------------------------------------------------
  #
  # The maester is not summoned to a house whose records could not be
  # consulted. Without a block, `call_service` returns the data of a success
  # and raises Servus::Failure for a failure, which ApiController answers; so
  # the second call only happens after the first succeeded.
  class SummonsController < ApiController
    # POST /citadel/houses/:house_id/summons
    def create
      records = call_service(Citadel::ConsultRecords::Service, house_id: params[:house_id].to_i)

      call_service(Citadel::SummonMaester::Service, house: records.house.name) do |on|
        # SummonMaester succeeds with no data, so there is nothing to render.
        on.success { head :accepted }
      end
    end
  end
end
