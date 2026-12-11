# frozen_string_literal: true

module Ledger
  module StreamEntries
    # =========================================================================
    # Ledger::StreamEntries::Service — a service that streams
    # =========================================================================
    #
    # Features exercised:
    #   - `stream`, returning a completed call whose data is a Servus::Stream
    #   - A `stream` schema for the values written
    #   - `stream_validation`, choosing how many values are checked
    #   - A decline before the stream starts, and one in the middle of it
    #
    # -------------------------------------------------------------------------
    # What streaming is for
    # -------------------------------------------------------------------------
    #
    # A vault's ledger can be long. Building the whole list before answering
    # holds every row in memory and makes the client wait for the last one
    # before it sees the first.
    #
    # `stream` hands back a Servus::Stream instead. The block does not run when
    # `call` does: it runs when the stream is read, a value at a time. The
    # service writes plain hashes, and whoever reads the stream decides what
    # they become. Ledger::EntriesController sends the same stream as
    # newline-delimited JSON from one action and as server-sent events from
    # another.
    #
    # -------------------------------------------------------------------------
    # Two places to decline
    # -------------------------------------------------------------------------
    #
    # Before `stream`, nothing has been sent, so a decline is an ordinary
    # decline response and the controller answers with its status.
    #
    # Inside the block the response is already a completed call and values may have
    # been read. `decline` is the same call in both places: inside the block
    # it ends the stream there and leaves the decline on `stream.reason`. An exception this service declares with rescue_from does
    # the same, so a vault deleted mid-read ends the stream with
    # :record_not_found rather than a broken connection.
    class Service < ApplicationService
      schema(
        arguments: {
          type: "object",
          required: %w[vault],
          properties: {
            vault: { "description" => "A Vault or its id" }
          }
        },
        stream: {
          type: "object",
          required: %w[id direction amount],
          properties: {
            id: { "$ref" => "#/core/$defs/record_id" },
            direction: { "type" => "string", "enum" => %w[debit credit] },
            amount: { "$ref" => "#/core/$defs/gold_dragons" },
            memo: { "type" => %w[string null] }
          }
        }
      )

      # The default checks only the first value, which catches a wrong shape
      # at almost no cost. A ledger is worth checking in full; `:off` skips
      # the check. `config.stream_validation` sets the default for every
      # service.
      stream_validation :all

      lazily :vault, finds: Vault

      def call
        # The full code: Citadel has a vault_sealed of its own.
        decline(:"ledger.vault_sealed") if vault.sealed?

        stream do |out|
          vault.ledger_entries.find_each do |entry|
            decline(:"ledger.vault_sealed") if vault.reload.sealed?

            out << entry.slice(:id, :direction, :amount, :memo).symbolize_keys
          end
        end
      end
    end
  end
end
