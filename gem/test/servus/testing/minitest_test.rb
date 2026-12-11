# frozen_string_literal: true

require_relative '../../test_helper'

# Each assertion is tested twice: once where it passes, and once where it
# fails with the message it gives.
class MinitestAssertionsTest < Minitest::Test
  include Servus::Testing::Minitest

  class Transfer < Servus::Base
    schema arguments: {
      type: 'object',
      required: %w[amount],
      properties: { amount: { type: 'integer' } }
    }

    emits :gold_transferred, on: :complete

    def call
      decline(:'treasury.insufficient_funds', data: { available: 10 }) if amount > 10

      complete(transferred: amount)
    end
  end

  class Forbidden < Servus::Base
    def call
      error!(:account_frozen)
    end
  end

  class Caller < Servus::Base
    def call
      Transfer.call(amount: 5)
      Transfer.call_async(amount: 7)
      complete
    end
  end

  def setup
    ActiveJob::Base.queue_adapter.enqueued_jobs.clear
  end

  # Runs the assertion and returns the message it failed with.
  def failure_of(&)
    error = assert_raises(Minitest::Assertion, &)
    error.message
  end

  def test_assert_completed_passes_for_a_completed_response
    assert_completed Transfer.call(amount: 5)
  end

  def test_assert_completed_names_the_reason_of_a_decline
    message = failure_of { assert_completed Transfer.call(amount: 50) }

    assert_match(/declined with reason/, message)
  end

  def test_assert_declined_matches_a_code_its_data_and_its_kind
    result = Transfer.call(amount: 50)

    assert_declined result, :'treasury.insufficient_funds', kind: :unprocessable, data: { available: 10 }
  end

  def test_assert_declined_matches_a_group
    assert_declined Transfer.call(amount: 50), :treasury
  end

  def test_assert_declined_compares_data_with_equality
    message = failure_of { assert_declined Transfer.call(amount: 50), data: { available: 11 } }

    assert_equal "expected reason data #{{ available: 11 }.inspect}, got #{{ available: 10 }.inspect}", message
  end

  def test_assert_declined_fails_for_a_completed_response
    message = failure_of { assert_declined Transfer.call(amount: 5) }

    assert_equal 'expected a declined response, but it completed', message
  end

  def test_assert_emits_event_returns_the_event
    event = assert_emits_event(:gold_transferred, payload: { transferred: 5 }) { Transfer.call(amount: 5) }

    assert_equal 'MinitestAssertionsTest::Transfer', event.metadata.service
  end

  def test_assert_emits_event_lists_the_events_emitted
    message = failure_of { assert_emits_event(:gold_lost) { Transfer.call(amount: 5) } }

    assert_match(/Emitted: \[:gold_transferred\]/, message)
  end

  def test_refute_emits_event_passes_when_the_event_is_not_emitted
    refute_emits_event(:gold_transferred) { Transfer.call(amount: 50) }
  end

  def test_refute_emits_event_fails_when_the_event_is_emitted
    message = failure_of { refute_emits_event(:gold_transferred) { Transfer.call(amount: 5) } }

    assert_match(/not to be emitted/, message)
  end

  def test_assert_service_called_runs_the_service
    called = assert_service_called(Transfer, with: { amount: 5 }) { Caller.call }

    assert_equal({ amount: 5 }, called)
  end

  def test_assert_service_called_records_an_async_call_and_enqueues_nothing
    assert_service_called(Transfer, with: { amount: 7 }, async: true) { Caller.call }

    assert_empty ActiveJob::Base.queue_adapter.enqueued_jobs
  end

  def test_assert_service_called_names_the_calls_it_saw
    message = failure_of { assert_service_called(Transfer, with: { amount: 9 }) { Caller.call } }

    assert message.end_with?("was called with #{{ amount: 5 }.inspect}"), message
  end

  def test_refute_service_called_passes_when_the_service_is_not_called
    refute_service_called(Transfer) { Forbidden.call rescue nil } # rubocop:disable Style/RescueModifier
  end

  def test_assert_service_called_puts_the_class_method_back
    assert_service_called(Transfer) { Caller.call }

    refute_includes Transfer.singleton_class.instance_methods(false), :call
  end

  def test_assert_service_error_returns_the_error
    error = assert_service_error(:account_frozen) { Forbidden.call }

    assert_equal :conflict, error.reason.kind
  end

  def test_assert_service_error_fails_when_nothing_is_raised
    message = failure_of { assert_service_error { Transfer.call(amount: 5) } }

    assert_equal 'expected a Servus::Error to be raised, but nothing was raised', message
  end

  def test_an_assertion_failing_inside_the_block_fails_the_test
    assert_raises(Minitest::Assertion) do
      refute_emits_event(:anything) { assert_equal 1, 2 }
    end
  end

  def test_assert_schema_passes_for_a_declared_schema
    assert_schema Transfer, :arguments
  end

  def test_the_response_builders_are_included
    assert_declined servus_declined_response(:account_frozen), :account_frozen
  end
end
