# frozen_string_literal: true

module Treasury
  # ===========================================================================
  # Treasury::TransfersController — Servus at the HTTP boundary
  # ===========================================================================
  #
  # Features exercised:
  #   - call_service with on.success and on.failure
  #   - on.failure matching a code and a group, and the order they are tried in
  #   - A failure handled here, and failures left to ApiController
  #   - call_service returning data, so one action runs two services
  #   - rescue_from one kind's Servus::Failure subclass
  #
  # ---------------------------------------------------------------------------
  # What call_service does
  # ---------------------------------------------------------------------------
  #
  # It calls the service and runs the handler for the outcome. Servus renders
  # nothing itself: the action says what a success looks like, and what each
  # failure it cares about looks like.
  #
  # `on.failure` matches a full code (:"treasury.insufficient_gold") or a group
  # (:treasury), or a kind given as `kind: :unprocessable`, in the order the
  # handlers are written. A failure none of them matches raises
  # Servus::Failure, which ApiController answers. So this file has a branch
  # for the one failure it has something particular to say about and no
  # others.
  #
  # A handler that renders ends the action. Code after `call_service` runs
  # only when nothing has been rendered.
  class TransfersController < ApiController
    # Every kind has its own Servus::Failure subclass. This one is declared
    # after ApiController's rescue_from Servus::Failure and is more specific,
    # so Rails picks it for an `unavailable` failure and nothing else. The
    # raven service's `error!` raises exactly this class.
    rescue_from Servus::Failure::Unavailable do |failure|
      response.headers["Retry-After"] = 1.hour.to_i.to_s

      render json: { error: failure.error.to_h }, status: failure.status
    end

    # POST /treasury/transfers
    def create
      call_service(Treasury::TransferGold::Service, transfer_params) do |on|
        on.success { |data| render json: { transfer: data.as_json }, status: :created }

        # The treasury's clients want to know where to turn when a vault runs
        # dry, which no other failure needs.
        on.failure(:"treasury.insufficient_gold") do |error|
          render json: { error: error.to_h, lender: "Iron Bank of Braavos" }, status: :unprocessable_entity
        end

        # A group: every other code under `treasury`. Handlers are tried in
        # the order they are written, so :"treasury.insufficient_gold", which is in this
        # group too, never gets here. Swap the two and it always would.
        on.failure(:treasury) do |error|
          render json: { error: error.to_h, appeal_to: "Master of Coin" }, status: status_of(error)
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

    def status_of(error)
      Servus::Errors.catalog.kinds.status(error.kind)
    end

    def transfer_params
      {
        from_vault_id: params[:from_vault_id]&.to_i,
        to_vault_id: params[:to_vault_id]&.to_i,
        gold_dragons: params[:gold_dragons]&.to_i
      }
    end
  end
end
