# frozen_string_literal: true

module RuboCop
  module Cop
    module Servus
      # A service's data is read only after checking that it completed. A
      # declined response has no data, so reading it straight off the call
      # gives nil and the failure shows up somewhere else.
      #
      # Only a call chained straight into `.data` is checked. Off by default:
      # a service that cannot decline is read this way safely.
      #
      # @example
      #   # bad
      #   vault = Treasury::Open::Service.call(house:).data.vault
      #
      #   # good
      #   result = Treasury::Open::Service.call(house:)
      #   return result unless result.completed?
      #
      #   vault = result.data.vault
      class UncheckedResponse < Base
        MSG = 'Check `completed?` before reading `data`. A declined response has none.'

        # @!method data_of_call(node)
        def_node_matcher :data_of_call, <<~PATTERN
          (send (send $const :call ...) :data)
        PATTERN

        def on_send(node)
          receiver = data_of_call(node)
          return unless receiver
          return unless receiver.const_name.match?(service_pattern)

          add_offense(node)
        end

        private

        def service_pattern
          Regexp.new(cop_config.fetch('ServicePattern', 'Service\z'))
        end
      end
    end
  end
end
