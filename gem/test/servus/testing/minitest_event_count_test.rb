# frozen_string_literal: true

require_relative '../../test_helper'
require_relative 'minitest_test'

# assert_emits_event's count: exactly that many matching events, or a failure counting them.
class MinitestEventCountTest < Minitest::Test
  include Servus::Testing::Minitest

  Transfer = MinitestAssertionsTest::Transfer

  # Runs the assertion and returns the message it failed with.
  def failure_of(&)
    error = assert_raises(Minitest::Assertion, &)
    error.message
  end

  def test_assert_emits_event_with_a_count_passes_when_it_is_emitted_that_many_times
    event = assert_emits_event(:gold_transferred, count: 1) { Transfer.call(amount: 5) }

    assert_equal({ transferred: 5 }, event.payload)
  end

  def test_assert_emits_event_with_a_count_fails_when_it_is_emitted_more_often
    message = failure_of do
      assert_emits_event(:gold_transferred, count: 1) do
        Transfer.call(amount: 5)
        Transfer.call(amount: 6)
      end
    end

    assert_match(/to be emitted 1 time, but it was emitted 2 times/, message)
  end

  def test_assert_emits_event_with_a_count_counts_only_the_matching_payload
    assert_emits_event(:gold_transferred, payload: { transferred: 6 }, count: 1) do
      Transfer.call(amount: 5)
      Transfer.call(amount: 6)
    end
  end
end
