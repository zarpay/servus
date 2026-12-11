# frozen_string_literal: true

require_relative 'response_builders'
require_relative 'stream_helpers'
require_relative 'event_capture'
require_relative 'call_recorder'
require_relative 'outcome_checks'

module Servus
  module Testing
    # The Servus test helpers as Minitest assertions: the same checks as the
    # RSpec matchers, plus the response builders and stream helpers.
    #
    # Expected data, payloads and arguments are compared with +==+. For a
    # looser check, take what a block assertion returns and assert on it.
    #
    # @example
    #   require 'servus/testing/minitest'
    #
    #   class TransferGoldTest < ActiveSupport::TestCase
    #     include Servus::Testing::Minitest
    #
    #     test 'declines when the vault is short' do
    #       result = Treasury::TransferGold::Service.call(**args)
    #
    #       assert_declined result, :"treasury.insufficient_funds"
    #     end
    #   end
    module Minitest
      include ResponseBuilders
      include StreamHelpers

      # Passes for a completed response.
      #
      # @param result [Servus::Response]
      # @return [true]
      def assert_completed(result)
        problem = OutcomeChecks.completed_problem(result)

        assert problem.nil?, -> { problem }
      end

      # Passes for a declined response. +name+ is a full code or a group its
      # code sits under.
      #
      # @param result [Servus::Response]
      # @param name [Symbol, nil]
      # @param kind [Symbol, nil]
      # @param message [String, nil]
      # @param data [Object, nil] compared with +==+
      # @return [true]
      #
      # @example
      #   assert_declined result, :"treasury.insufficient_funds", data: { available: 10 }
      #   assert_declined result, kind: :conflict
      def assert_declined(result, name = nil, kind: nil, message: nil, data: nil)
        problem = OutcomeChecks.declined_problem(
          result,
          name: name,
          kind: kind,
          message: message,
          data: data,
          data_match: ->(expected_data, actual_data) { expected_data == actual_data }
        )

        assert problem.nil?, -> { problem }
      end

      # Passes when the block emits the event, given as a name or an Event
      # class, with the payload when one is given.
      #
      # @param event [Symbol, Class]
      # @param payload [Hash, nil] compared with +==+
      # @yield the code under test
      # @return [Servus::Testing::EventCapture::Event] the matching event
      #
      # @example
      #   event = assert_emits_event(:gold_transferred_event) { service.call(**args) }
      #   assert_equal 'User#9', event.metadata.actor
      def assert_emits_event(event, payload: nil, &)
        name    = EventCapture.name_of(event)
        events  = EventCapture.capture(&)
        named   = events.select { |emitted| emitted.name == name }
        matched = named.find { |emitted| payload.nil? || emitted.payload == payload }

        assert matched, -> { emits_event_problem(name, payload, events, named) }
        matched
      end

      # Passes when the block does not emit the event.
      #
      # @param event [Symbol, Class]
      # @yield the code under test
      # @return [true]
      def refute_emits_event(event, &)
        name    = EventCapture.name_of(event)
        emitted = EventCapture.capture(&).find { |captured| captured.name == name }

        failure = -> { "expected event :#{name} not to be emitted, but it was.\nPayload: #{emitted.payload.inspect}" }

        refute emitted, failure
      end

      # Passes when the block calls the service, with the arguments when they
      # are given. A call runs the service as usual; with +async: true+, no
      # job is enqueued.
      #
      # @param service_class [Class]
      # @param with [Hash, nil] the arguments, compared with +==+
      # @param async [Boolean] expect +call_async+ rather than +call+
      # @yield the code under test
      # @return [Hash] the matching call's arguments
      def assert_service_called(service_class, with: nil, async: false, &)
        calls   = CallRecorder.record(service_class, async:, &)
        matched = calls.find { |args| with.nil? || args == with }

        expected = call_description(async, with)
        failure  = -> { "expected #{service_class} to receive #{expected}, but it #{calls_description(calls)}" }

        assert matched, failure
        matched
      end

      # Passes when the block does not call the service.
      #
      # @param service_class [Class]
      # @param async [Boolean] watch +call_async+ rather than +call+
      # @yield the code under test
      # @return [true]
      def refute_service_called(service_class, async: false, &)
        calls = CallRecorder.record(service_class, async:, &)

        expected = call_description(async, nil)
        failure  = -> { "expected #{service_class} not to receive #{expected}, but it #{calls_description(calls)}" }

        assert calls.empty?, failure
      end

      # Passes when the block raises a Servus::Error, as an action does for a
      # decline it has no handler for.
      #
      # @param name [Symbol, nil] a full code or a group
      # @param kind [Symbol, nil]
      # @yield the code under test
      # @return [Servus::Error] the error raised
      def assert_service_error(name = nil, kind: nil)
        error = nil

        begin
          yield
        rescue Servus::Error => e
          error = e
        end

        problem = OutcomeChecks.service_error_problem(error&.reason, name:, kind:)
        assert problem.nil?, -> { problem }
        error
      end

      # Passes when a service or event class declares a schema of that kind.
      #
      # @param klass [Class]
      # @param schema_type [Symbol] such as +:arguments+ or +:result+
      # @return [true]
      def assert_schema(klass, schema_type)
        assert klass.schema_for(schema_type), -> { "expected #{klass.name} to have a #{schema_type} schema defined" }
      end

      private

      def emits_event_problem(name, payload, events, named)
        if named.empty?
          "expected event :#{name} to be emitted, but it was not.\nEmitted: #{events.map(&:name)}"
        else
          got = named.map { |event| "  payload: #{event.payload.inspect}" }
          "expected event :#{name} with payload #{payload.inspect}, got:\n#{got.join("\n")}"
        end
      end

      def call_description(async, with)
        method = async ? 'call_async' : 'call'
        return method unless with

        "#{method} with #{with.inspect}"
      end

      def calls_description(calls)
        return 'was not called' if calls.empty?

        "was called with #{calls.map(&:inspect).join(', ')}"
      end
    end
  end
end
