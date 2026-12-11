# frozen_string_literal: true

require 'lint_roller'
require 'pathname'

require_relative '../../servus/version'

module RuboCop
  module Servus
    # Tells RuboCop about the Servus cops and their default configuration.
    class Plugin < LintRoller::Plugin
      # @return [LintRoller::About]
      def about
        LintRoller::About.new(
          name: 'servus',
          version: ::Servus::VERSION,
          homepage: 'https://github.com/zarpay/servus',
          description: 'Cops for apps built on Servus services.'
        )
      end

      # @param context [LintRoller::Context]
      # @return [Boolean]
      def supported?(context)
        context.engine == :rubocop
      end

      # @param _context [LintRoller::Context]
      # @return [LintRoller::Rules]
      def rules(_context)
        default_config = Pathname.new(__dir__).join('default.yml')

        LintRoller::Rules.new(
          type: :path,
          config_format: :rubocop,
          value: default_config
        )
      end
    end
  end
end
