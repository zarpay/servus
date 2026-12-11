# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::HousesController — letting Rails do the rest
  # ===========================================================================
  #
  # Features exercised:
  #   - call_service with no handlers at all
  #   - @result, read by the view
  #   - An unhandled decline with no rescue_from: Rails answers with the status
  #     of its kind
  #
  # ---------------------------------------------------------------------------
  # The least an action can say
  # ---------------------------------------------------------------------------
  #
  # With no on.complete, a completed call leaves the action alone and Rails renders
  # the template as it always does. `call_service` keeps the whole Response in
  # @result, which is where the view finds the data.
  #
  # This controller is not an ApiController, so nothing here rescues
  # Servus::Error. It does not need to: Servus tells Rails the status of
  # every kind, the way Rails already knows ActiveRecord::RecordNotFound is a
  # 404. A missing house gets the 404 page and a sealed vault the 409, without
  # a line about either.
  class HousesController < ApplicationController
    # GET /citadel/houses/:house_id
    def show
      call_service(Citadel::ConsultRecords::Service, house_id: params[:house_id].to_i)
    end
  end
end
