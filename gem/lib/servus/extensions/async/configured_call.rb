# frozen_string_literal: true

module Servus
  module Extensions
    module Async
      # A service with the scheduling options of one call, from
      # +Service.set(...)+. Its only method is {#call_async}.
      #
      # @example
      #   Treasury::TransferGold::Service.set(wait: 5.minutes).call_async(**args)
      class ConfiguredCall
        # The options ActiveJob schedules a job by.
        OPTIONS = %i[wait wait_until queue priority].freeze

        # @param service [Class<Servus::Base>]
        # @param options [Hash] scheduling options
        # @raise [ArgumentError] for an option not in {OPTIONS}
        def initialize(service, options)
          unknown = options.keys - OPTIONS
          if unknown.any?
            given = unknown.map(&:inspect).join(', ')
            known = OPTIONS.map(&:inspect).join(', ')
            raise ArgumentError, "unknown scheduling option #{given} for #{service}.set. Known: #{known}"
          end

          @service = service
          @options = options.compact.freeze
          freeze
        end

        # Enqueues the service with these options.
        #
        # @param args [Hash] the service's arguments
        # @return [ActiveJob::Base, false] the enqueued job
        def call_async(**args)
          @service.send(:enqueue_async, args, @options)
        end
      end
    end
  end
end
