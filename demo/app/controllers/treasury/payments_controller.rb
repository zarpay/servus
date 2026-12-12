# frozen_string_literal: true

module Treasury
  # ===========================================================================
  # Treasury::PaymentsController — one action, more than one format
  # ===========================================================================
  #
  # Features exercised:
  #   - respond_to inside on.complete and on.decline
  #   - A decline handler with no branch for the request's format
  #   - A custom kind answered by Rails with the catalog's status
  #
  # ---------------------------------------------------------------------------
  # Handlers are ordinary controller code
  # ---------------------------------------------------------------------------
  #
  # A handler's block runs in the action, so respond_to works in it as it does
  # anywhere. The form gets a page back and the API client gets JSON, from the
  # same service call.
  #
  # The decline handler below only speaks HTML: it re-renders the form. A JSON
  # client that hits the same decline has no branch, and Servus treats that as
  # "this handler has nothing to say": the decline is raised as if the handler
  # were not there. Nothing rescues it in this controller, so Rails answers
  # with the status of its kind.
  class PaymentsController < ApplicationController
    # POST /treasury/payments
    def create
      call_service(Treasury::TransferGold::Service, payment_params) do |on|
        on.complete do |data|
          respond_to do |format|
            format.html { render :receipt, status: :created }
            format.json { render json: { payment: data.as_json }, status: :created }
          end
        end

        on.decline(:"treasury.insufficient_gold") do |reason|
          respond_to do |format|
            format.html { render :refused, status: :unprocessable_entity, locals: { reason: reason } }
          end
        end
      end
    end

    private

    def payment_params
      {
        from_vault_id: params[:from_vault_id].to_i,
        to_vault_id: params[:to_vault_id].to_i,
        gold_dragons: params[:gold_dragons].to_i
      }
    end
  end
end
