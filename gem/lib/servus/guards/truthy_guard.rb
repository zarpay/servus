# frozen_string_literal: true

module Servus
  module Guards
    # Passes when every named attribute of an object is truthy.
    #
    # @example
    #   enforce_truthy!(on: user, check: [:active, :verified])
    class TruthyGuard < Servus::Guard
      error :'servus.guards.truthy'

      message '%<class_name>s.%<failed_attr>s must be truthy (got %<value>s)' do
        message_data
      end

      # @return [Boolean] true if every attribute is truthy
      def test?
        Array(check).all? { |attr| !!on.public_send(attr) }
      end

      private

      def message_data
        object = kwargs[:on]
        check  = kwargs[:check]
        failed = find_failing_attribute(object, Array(check))

        {
          failed_attr: failed,
          class_name: object.class.name,
          value: object.public_send(failed).inspect
        }
      end

      def find_failing_attribute(object, checks)
        checks.find { |attr| !object.public_send(attr) }
      end
    end
  end
end
