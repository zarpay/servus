# frozen_string_literal: true

module Servus
  module Errors
    # The broad categories a failure can belong to, each with the HTTP status
    # the Rails layer answers with. The core uses the names only.
    class Kinds
      # The kinds Servus ships. A catalog's +kinds:+ section adds to them or
      # changes a status.
      DEFAULTS = {
        invalid: 422,
        unauthorized: 401,
        forbidden: 403,
        not_found: 404,
        conflict: 409,
        unprocessable: 422,
        rate_limited: 429,
        unavailable: 503,
        internal: 500
      }.freeze

      # @param statuses [Hash{Symbol => Integer}] kinds to add, or defaults to change
      def initialize(statuses = {})
        @statuses = DEFAULTS.merge(statuses.to_h { |kind, status| [kind.to_sym, Integer(status)] }).freeze
      end

      # @return [Array<Symbol>]
      def names
        @statuses.keys
      end

      # @param kind [Symbol, String]
      # @return [Boolean]
      def known?(kind)
        @statuses.key?(kind.to_sym)
      end

      # @param kind [Symbol, String]
      # @return [Integer] the HTTP status for the kind
      # @raise [KeyError] for a kind that is not defined
      def status(kind)
        @statuses.fetch(kind.to_sym)
      end

      # @return [Hash{Symbol => Integer}]
      def to_h
        @statuses
      end
    end
  end
end
