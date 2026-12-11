# frozen_string_literal: true

module Servus
  module Testing
    # The checks behind +be_completed+, +be_declined+ and
    # +raise_service_error+, and their Minitest assertions. Each returns a
    # failure message, or nil when the check passes.
    module OutcomeChecks
      extend self

      # @param result [Object]
      # @return [String, nil]
      def completed_problem(result)
        return "expected a Servus::Response, got #{result.class}" unless result.is_a?(Servus::Response)
        return nil if result.completed?

        "expected a completed response, but it declined with reason: #{result.reason.message}"
      end

      # A name is matched as the reason's full code or a group its code sits
      # under, as {Servus::Reason#matches?} matches it.
      #
      # @param result [Object]
      # @param data_match [Proc] given the expected data and the reason's data
      # @param expected [Hash] any of +name:+ (a full code or a group),
      #   +kind:+, +message:+ and +data:+
      # @return [String, nil]
      def declined_problem(result, data_match:, **expected)
        return "expected a Servus::Response, got #{result.class}" unless result.is_a?(Servus::Response)
        return 'expected a declined response, but it completed' if result.completed?

        reason = result.reason

        identity_problem(reason, expected[:name], expected[:kind]) ||
          content_problem(reason, expected[:message], expected[:data], data_match)
      end

      # @param reason [Servus::Reason, nil] the raised error's reason, or nil
      #   when nothing was raised
      # @param name [Symbol, nil]
      # @param kind [Symbol, nil]
      # @return [String, nil]
      def service_error_problem(reason, name: nil, kind: nil)
        expected = +'a Servus::Error'
        expected << " matching #{name.inspect}" if name
        expected << " of kind #{kind.inspect}" if kind

        return "expected #{expected} to be raised, but nothing was raised" if reason.nil?
        return nil if identity_problem(reason, name, kind).nil?

        "expected #{expected} to be raised, but #{reason.code.inspect} (kind #{reason.kind.inspect}) was raised"
      end

      private

      def identity_problem(reason, name, kind)
        actual = "got code #{reason.code.inspect} (kind #{reason.kind.inspect})"

        if name && !reason.matches?(name)
          "expected a decline matching #{name.inspect}, #{actual}"
        elsif kind && !reason.matches?(kind:)
          "expected a decline of kind #{kind.inspect}, #{actual}"
        end
      end

      def content_problem(reason, message, data, data_match)
        actual_data = reason.to_h[:data]

        if message && reason.message != message
          "expected reason message #{message.inspect}, got #{reason.message.inspect}"
        elsif data && !data_match.call(data, actual_data)
          "expected reason data #{data.inspect}, got #{actual_data.inspect}"
        end
      end
    end
  end
end
