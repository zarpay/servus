# frozen_string_literal: true

module Ledger
  # ===========================================================================
  # Ledger::PostingsController — what a handler returns, and what it ends
  # ===========================================================================
  #
  # Features exercised:
  #   - call_service returning the value of the handler that ran
  #   - A decline handler that does not render, which makes its step optional
  #   - A handler that renders, which ends the action
  #   - after_action still running after a handler ended the action
  #
  # ---------------------------------------------------------------------------
  # Two kinds of handler
  # ---------------------------------------------------------------------------
  #
  # A handler that renders is the end of the action: Servus stops it there, so
  # nothing after `call_service` runs and nothing renders twice. Callbacks
  # declared with after_action are Rails's business and still run.
  #
  # A handler that does not render is just a block with a value. `call_service`
  # returns that value and the action carries on. That is how a step becomes
  # optional: a decline the action can live with is turned into a fallback.
  class PostingsController < ApiController
    after_action :name_the_vault

    # POST /ledger/vaults/:vault_id/postings
    def create
      entry = call_service(Ledger::RecordEntry::Service, entry_params) do |on|
        on.complete(&:entry)

        # Renders, so the action ends here. The balance below is never read.
        on.decline(:"ledger.invalid_entry") { |reason| render json: { reason: reason.to_h }, status: :unprocessable_entity }
      end

      render json: { entry: entry.as_json, balance: balance }, status: :created
    end

    private

    # The optional step. A sealed vault keeps its balance to itself, and a
    # posting is still worth answering without it, so that one decline becomes
    # nil. Any other decline has no handler and is raised.
    def balance
      call_service(Citadel::ConsultRecords::Service, house_id: params[:house_id].to_i) do |on|
        on.complete { |records| records.house.vault.gold_dragons }
        on.decline(:"citadel.vault_sealed") { nil }
      end
    end

    def entry_params
      { vault: params[:vault_id].to_i, direction: params[:direction], amount: params[:amount].to_i }
    end

    def name_the_vault
      response.headers["X-Ledger-Vault"] = params[:vault_id]
    end
  end
end
