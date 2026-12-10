# frozen_string_literal: true

require 'digest'
require 'json'

module Servus
  module Events
    # One service to enqueue with one set of params. Routers return these; the
    # Bus drops duplicates by {#key} and enqueues the rest.
    #
    # @example
    #   Invocation.new(
    #     service: Notifications::Send::Service,
    #     params:  { user_id: "abc-123" },
    #     options: { queue: :mailers }
    #   )
    class Invocation
      # The options a job is scheduled by.
      OPTIONS = %i[queue wait wait_until priority].freeze

      # @return [Class] the service class to enqueue
      attr_reader :service

      # @return [Hash] keyword arguments for the service
      attr_reader :params

      # @return [Hash] scheduling options: +queue+, +wait+, +wait_until+,
      #   +priority+
      attr_reader :options

      # @param service [Class] the service class
      # @param params [Hash] keyword arguments for the service
      # @param options [Hash] scheduling options
      # @raise [ArgumentError] for an option not in {OPTIONS}
      def initialize(service:, params:, options: {})
        unknown = options.keys - OPTIONS
        if unknown.any?
          raise ArgumentError,
                "unknown scheduling option #{unknown.map(&:inspect).join(', ')} for #{service}. " \
                "Known: #{OPTIONS.map(&:inspect).join(', ')}"
        end

        @service = service
        @params  = params
        @options = options
      end

      # Enqueues the service through +call_async+, with the scheduling options.
      #
      # @return [void]
      # @raise [Servus::Events::Errors::AsyncBackendMissingError] if ActiveJob is not loaded
      def enqueue
        raise Errors::AsyncBackendMissingError.for(service) unless service.respond_to?(:call_async)

        service.set(**async_options).call_async(**params)
      end

      # The deduplication key. It covers the service and params only: identity
      # is what to call, not how to schedule it.
      #
      # @return [String] SHA-256 hex digest
      def key
        Digest::SHA256.hexdigest("#{service}:#{params.to_json}")
      end

      private

      def async_options
        options.compact
      end
    end
  end
end
