# frozen_string_literal: true

module Servus
  module Guards
    # Passes when an attribute of an object is the expected value, or one of
    # several.
    #
    # @example
    #   enforce_state!(on: account, check: :status, is: [:active, :trial])
    class StateGuard < Servus::Guard
      error :'servus.guards.state'

      message '%<class_name>s.%<attr>s must be %<expected>s (got %<actual>s)' do
        message_data
      end

      # @return [Boolean] true if the attribute is an expected value
      def test?
        Array(kwargs[:is]).include?(on.public_send(check))
      end

      private

      def message_data
        object   = kwargs[:on]
        attr     = kwargs[:check]
        expected = kwargs[:is]

        {
          attr: attr,
          class_name: object.class.name,
          actual: object.public_send(attr),
          expected: format_expected(expected)
        }
      end

      def format_expected(expected)
        expected.is_a?(Array) ? "one of #{expected.join(', ')}" : expected.to_s
      end
    end
  end
end
