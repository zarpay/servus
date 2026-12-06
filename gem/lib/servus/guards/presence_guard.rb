# frozen_string_literal: true

module Servus
  module Guards
    # Passes when every value given is present: not nil and not empty.
    #
    # @example
    #   enforce_presence!(user: user, account: account)
    class PresenceGuard < Servus::Guard
      error :'servus.guards.presence'

      message '%<key>s must be present (got %<value>s)' do
        message_data
      end

      # @return [Boolean] true if every value is present
      def test?
        kwargs.all? { |_, value| present?(value) }
      end

      private

      def message_data
        failed_key, failed_value = find_failing_entry

        {
          key: failed_key,
          value: failed_value.inspect
        }
      end

      def find_failing_entry
        kwargs.find { |_, value| !present?(value) }
      end

      def present?(value)
        return false if value.nil?
        return !value.empty? if value.respond_to?(:empty?)

        true
      end
    end
  end
end
