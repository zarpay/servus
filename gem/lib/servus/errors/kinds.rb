# frozen_string_literal: true

module Servus
  module Errors
    # The broad categories a failure can belong to, each with the HTTP status
    # the Rails layer answers with. The core uses the names only.
    class Kinds
      # The kinds Servus ships. A catalog's +kinds:+ section adds to them or
      # changes a status.
      DEFAULTS = {
        bad_request: 400,
        unauthorized: 401,
        payment_required: 402,
        forbidden: 403,
        not_found: 404,
        not_acceptable: 406,
        timeout: 408,
        conflict: 409,
        gone: 410,
        precondition_failed: 412,
        too_large: 413,
        unsupported: 415,
        invalid: 422,
        unprocessable: 422,
        locked: 423,
        rate_limited: 429,
        internal: 500,
        not_implemented: 501,
        bad_gateway: 502,
        unavailable: 503,
        gateway_timeout: 504
      }.freeze

      # @param statuses [Hash{Symbol => Integer}] kinds to add, or defaults to change
      def initialize(statuses = {})
        @statuses = DEFAULTS.merge(statuses.transform_keys(&:to_sym))
      end

      # @return [Array<Symbol>]
      def names
        @statuses.keys
      end

      # @param kind [Symbol, String, nil]
      # @return [Boolean]
      def known?(kind)
        @statuses.key?(kind.to_s.to_sym)
      end

      # @return [Hash{Symbol => Integer}] every kind and its HTTP status
      def to_h
        @statuses.dup
      end

      # @param kind [Symbol, String]
      # @return [Integer] the HTTP status for the kind
      def status(kind)
        @statuses.fetch(kind.to_sym)
      end
    end
  end
end
