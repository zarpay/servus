# frozen_string_literal: true

module Ledger
  # ===========================================================================
  # Ledger::EntriesController — sending a stream
  # ===========================================================================
  #
  # Features exercised:
  #   - stream_body, with the content type and the serializer chosen here
  #   - stream_sse, with named events and without
  #   - The `decline` event that ends a declined stream
  #   - A decline before the stream starts, answered like any other
  #
  # ---------------------------------------------------------------------------
  # One service, two transports
  # ---------------------------------------------------------------------------
  #
  # Ledger::StreamEntries::Service writes hashes. Both actions call it, and
  # each decides what those hashes become. The service knows nothing about
  # JSON lines or server-sent events.
  #
  # If the service declines before it streams, `call_service` raises and
  # ApiController answers with the status of the kind, because no byte has
  # been sent yet.
  class EntriesController < ApiController
    # Needed by `stream_sse`, which writes to the response as it goes.
    include ActionController::Live

    # GET /ledger/vaults/:vault_id/entries
    #
    # The block turns each value into a piece of the body. The content type is
    # whatever the block produces: here, a JSON document per line.
    def index
      entries = call_service(Ledger::StreamEntries::Service, vault: params[:vault_id].to_i)

      stream_body(entries, content_type: "application/x-ndjson") { |entry| "#{entry.to_json}\n" }
    end

    # GET /ledger/vaults/:vault_id/entries/live
    #
    # Each value is sent as an `entry` event. A stream that declines part-way
    # cannot change its status, which was sent with the first byte, so it ends
    # with a `decline` event carrying `reason.to_h`.
    def live
      entries = call_service(Ledger::StreamEntries::Service, vault: params[:vault_id].to_i)

      stream_sse(entries, event: "entry")
    end

    # GET /ledger/vaults/:vault_id/entries/feed
    #
    # Without `event:` the values are sent as plain `data:` lines, which a
    # browser's EventSource delivers to `onmessage`. A declined stream still
    # ends with a named `decline` event.
    def feed
      entries = call_service(Ledger::StreamEntries::Service, vault: params[:vault_id].to_i)

      stream_sse(entries)
    end
  end
end
