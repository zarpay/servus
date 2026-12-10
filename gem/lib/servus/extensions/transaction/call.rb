# frozen_string_literal: true

module Servus
  module Extensions
    module Transaction
      # A database transaction that a failure rolls back.
      #
      # +failure+, a guard's +enforce!+ and +error!+ end a service with a
      # +throw+ (or, for +error!+, a raise). Rails commits a transaction block
      # that a +throw+ leaves, so a failure inside a plain
      # +ActiveRecord::Base.transaction+ block keeps the writes made before it.
      # {#transaction} rolls them back, then ends the service with the failure.
      module Call
        private

        # Runs the block in a transaction, and rolls it back if the block ends
        # the service with a failure.
        #
        # It always opens a savepoint, so the rollback holds even inside a
        # transaction the caller opened; the caller's own writes are kept.
        #
        # @param options [Hash] passed to +ActiveRecord::Base.transaction+, such as +isolation:+
        # @yield the work to do in the transaction
        # @return [Object] what the block returned
        #
        # @example
        #   def call
        #     transaction do
        #       from.withdraw!(amount)
        #       failure(:"treasury.limit_exceeded") if from.over_limit?
        #       to.deposit!(amount)
        #     end
        #     success(from_balance: from.balance)
        #   end
        def transaction(**options, &)
          failed = nil
          value = ActiveRecord::Base.transaction(**options, requires_new: true) do
            failed, result = catch_failure(&)
            raise ActiveRecord::Rollback if failed

            result
          end

          failed ? throw(:service_failure, failed) : value
        end

        # @return [Array(Servus::Response, nil), Array(nil, Object)] the failure
        #   the block ended with, or what it returned
        def catch_failure
          ended = true
          caught = catch(:service_failure) do
            result = yield
            ended = false
            result
          end
          ended ? [caught, nil] : [nil, caught]
        end
      end
    end
  end
end
