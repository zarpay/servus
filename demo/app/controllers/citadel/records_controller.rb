# frozen_string_literal: true

module Citadel
  # ===========================================================================
  # Citadel::RecordsController — a different envelope for failures
  # ===========================================================================
  #
  # Features exercised:
  #   - on.failure matching a kind
  #   - on.failure with no name, matching every failure
  #   - Reading the status of a kind from the catalog
  #
  # ---------------------------------------------------------------------------
  # Whose job the envelope is
  # ---------------------------------------------------------------------------
  #
  # A service decides what failed: the code, the kind, the message. How that
  # looks on the wire is the controller's decision. ApiController renders
  # `{ error: { ... } }`; this endpoint answers in the JSON:API shape instead,
  # and no service changes to make that happen.
  #
  # Handlers are tried in order, so the specific one comes first. The last has
  # no name and catches everything else, which means nothing here reaches
  # ApiController's rescue_from.
  class RecordsController < ApiController
    # GET /citadel/records/:house_id
    def show
      call_service(Citadel::ConsultRecords::Service, record_params) do |on|
        on.success { |data| render json: { records: data.as_json } }

        # A kind, not a code: any `not_found` failure, whatever its code.
        on.failure(kind: :not_found) { head :not_found }

        on.failure { |error| render json: { errors: [json_api_error(error)] }, status: status_of(error) }
      end
    end

    private

    def record_params
      { house_id: params[:house_id].to_i, depth: params[:depth] || "shallow" }
    end

    def json_api_error(error)
      { code: error.code, detail: error.message, status: status_of(error).to_s }
    end

    # The status belongs to the kind, and the catalog holds the kinds.
    def status_of(error)
      Servus::Errors.catalog.kinds.status(error.kind)
    end
  end
end
