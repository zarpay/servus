# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::RecordsController — a different envelope for declines
  # ===========================================================================
  #
  # Features exercised:
  #   - on.decline matching a kind
  #   - on.decline with no name, matching every decline
  #   - Reading the status of a kind from the catalog
  #
  # ---------------------------------------------------------------------------
  # Whose job the envelope is
  # ---------------------------------------------------------------------------
  #
  # A service decides why it declined: the code, the kind, the message. How that
  # looks on the wire is the controller's decision. ApiController renders
  # `{ reason: { ... } }`; this endpoint answers in the JSON:API shape instead,
  # and no service changes to make that happen.
  #
  # Handlers are tried in order, so the specific one comes first. The last has
  # no name and catches everything else, which means nothing here reaches
  # ApiController's rescue_from.
  class RecordsController < ApiController
    # GET /citadel/records/:house_id
    def show
      call_service(Citadel::ConsultRecords::Service, record_params) do |on|
        on.complete { |data| render json: { records: data.as_json } }

        # A kind, not a code: any `not_found` decline, whatever its code.
        on.decline(kind: :not_found) { head :not_found }

        on.decline { |reason| render json: { errors: [json_api_error(reason)] }, status: status_of(reason) }
      end
    end

    private

    def record_params
      { house_id: params[:house_id].to_i, depth: params[:depth] || "shallow" }
    end

    def json_api_error(reason)
      { code: reason.code, detail: reason.message, status: status_of(reason).to_s }
    end

    # The status belongs to the kind, and the catalog holds the kinds.
    def status_of(reason)
      Servus::Codes.catalog.kinds.status(reason.kind)
    end
  end
end
