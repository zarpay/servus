# frozen_string_literal: true

module Treasury
  # ===========================================================================
  # Treasury::TransfersController — Servus at the HTTP boundary
  # ===========================================================================
  #
  # Features exercised:
  #   - call_service with on.success and on.failure
  #   - A failure handled here, and failures left to ApiController
  #   - call_service returning data, so one action runs two services
  #
  # ---------------------------------------------------------------------------
  # What call_service does
  # ---------------------------------------------------------------------------
  #
  # It calls the service and runs the handler for the outcome. Servus renders
  # nothing itself: the action says what a success looks like, and what each
  # failure it cares about looks like.
  #
  # `on.failure` matches a code (:insufficient_gold, with or without its
  # group), a group (:treasury) or a kind (:unprocessable), in the order the
  # handlers are written. A failure none of them matches raises
  # Servus::Failure, which ApiController answers. So this file has a branch
  # for the one failure it has something particular to say about and no
  # others.
  #
  # A handler that renders ends the action. Code after `call_service` runs
  # only when nothing has been rendered.
  class TransfersController < ApiController
    # POST /treasury/transfers
    def create
      call_service(Treasury::TransferGold::Service, transfer_params) do |on|
        on.success { |data| render json: { transfer: data.as_json }, status: :created }

        # The treasury's clients want to know where to turn when a vault runs
        # dry, which no other failure needs.
        on.failure(:insufficient_gold) do |error|
          render json: { error: error.to_h, lender: "Iron Bank of Braavos" }, status: :unprocessable_entity
        end
      end
    end

    # POST /treasury/tributes
    #
    # Two services, one after the other. Without a block, `call_service`
    # returns the data of a success and raises on a failure, so the raven is
    # only sent if the gold moved and neither call needs a handler.
    #
    # The second service can end with `error!`, which raises Servus::Failure
    # too. ApiController answers that the same way.
    def tribute
      transfer = call_service(Treasury::TransferGold::Service, transfer_params)

      raven = call_service(Ravens::DispatchMessage::Service,
                           house_id: params[:house_id].to_i,
                           message: "A tribute of #{transfer.transferred} dragons is paid",
                           destination: params[:destination] || "kings_landing")

      render json: { transfer: transfer.as_json, raven: raven.as_json }, status: :created
    end

    private

    def transfer_params
      {
        from_vault_id: params[:from_vault_id]&.to_i,
        to_vault_id: params[:to_vault_id]&.to_i,
        gold_dragons: params[:gold_dragons]&.to_i
      }
    end
  end
end
