# frozen_string_literal: true

# rubocop:disable Metrics/BlockLength
require 'rspec/expectations'

require_relative 'event_capture'
require_relative 'call_recorder'
require_relative 'outcome_checks'

module Servus
  module Testing
    # RSpec matchers for testing Servus services and events.
    module Matchers
    end
  end
end

# Passes when the block emits the event, given as a symbol or an event class.
#
# @example
#   expect { service.call }.to emit_event(:gold_transferred).with(hash_including(amount: 50))
#
# @example Checking the event's metadata
#   expect { service.call }
#     .to emit_event(:gold_transferred)
#     .with_metadata(hash_including(actor: "gid://app/User/1"))
#
# @example Emitted once, and only once
#   expect { service.call }.to emit_event(:gold_transferred).once
#   expect { service.call }.to emit_event(:gold_transferred).exactly(2).times
RSpec::Matchers.define :emit_event do |_event_class_or_symbol|
  supports_block_expectations

  # Passes only when exactly this many events match.
  chain :exactly do |count|
    @expected_count = count
  end

  chain :once do
    @expected_count = 1
  end

  # Reads +exactly(2).times+ as English; changes nothing.
  chain(:times) { nil }

  chain :with do |payload|
    @expected_payload = payload
  end

  # Matches the event's metadata (Servus::Events::Metadata#to_h): actor,
  # attributes, service, correlation_id and the rest.
  chain :with_metadata do |metadata|
    @expected_metadata = metadata
  end

  # Defined as matches? rather than with +match+: RSpec's +match+ rescues an
  # expectation that fails inside it and returns false, which under +not_to+
  # would pass. A failing expectation in the block must fail the example.
  def matches?(block)
    @captured_events = Servus::Testing::EventCapture.capture(&block)
    @event_name      = Servus::Testing::EventCapture.name_of(expected)

    @named_events    = @captured_events.select { |event| event.name == @event_name }
    @matching_events = @named_events.select { |event| servus_event_matches?(event) }
    @matching_event  = @matching_events.first

    @expected_count ? @matching_events.size == @expected_count : !@matching_event.nil?
  end

  # True when the event matches both +with+ and +with_metadata+, each only
  # when it was given.
  def servus_event_matches?(event)
    unless @expected_payload.nil?
      payload_matcher = RSpec::Matchers::BuiltIn::Match.new(@expected_payload)
      return false unless payload_matcher.matches?(event.payload)
    end

    unless @expected_metadata.nil?
      metadata_matcher = RSpec::Matchers::BuiltIn::Match.new(@expected_metadata)
      return false unless metadata_matcher.matches?(event.metadata.to_h)
    end

    true
  end

  failure_message do
    if @expected_count && @matching_events.any?
      expected = { payload: @expected_payload, metadata: @expected_metadata }.compact
      count    = ->(n) { n == 1 ? '1 time' : "#{n} times" }
      got      = @matching_events.map { |event| "  payload: #{event.payload.inspect}" }

      "expected event :#{@event_name}#{" matching #{expected.inspect}" unless expected.empty?} to be emitted " \
        "#{count.call(@expected_count)}, but it was emitted #{count.call(@matching_events.size)}:\n#{got.join("\n")}"
    elsif @named_events.empty?
      emitted_names = @captured_events.map(&:name)

      "expected event :#{@event_name} to be emitted, but it was not.\n" \
        "Emitted: #{emitted_names}"
    else
      expected = { payload: @expected_payload, metadata: @expected_metadata }.compact
      got      = @named_events.map do |event|
        "  payload: #{event.payload.inspect}, metadata: #{event.metadata.to_h.inspect}"
      end

      "expected event :#{@event_name} to match #{expected.inspect}, got:\n#{got.join("\n")}"
    end
  end

  failure_message_when_negated do
    "expected event :#{@event_name} not to be emitted, but it was.\n" \
      "Payload: #{@matching_event.payload.inspect}"
  end
end

# Passes when the block calls the service. Without +.async+ the service
# runs as usual and the caller gets its response; with +.async+ no job is
# enqueued.
#
# @example
#   expect { action }.to call_service(SendEmail::Service).with(user_id: 1).async
RSpec::Matchers.define :call_service do |service_class|
  supports_block_expectations

  chain :with do |args|
    @expected_args = args
  end

  chain :async do
    @expect_async = true
  end

  # Defined as matches? for the same reason as emit_event's: an expectation
  # that fails in the block must fail the example, also under +not_to+.
  def matches?(block)
    @calls = Servus::Testing::CallRecorder.record(expected, async: @expect_async == true, &block)
    @calls.any? { |args| @expected_args.nil? || values_match?(@expected_args, args) }
  end

  failure_message do
    "expected #{service_class} to receive #{call_description}, but it #{received_description}"
  end

  failure_message_when_negated do
    "expected #{service_class} not to receive #{call_description}, but it #{received_description}"
  end

  # "call_async with {user_id: 1}", for the failure message.
  def call_description
    method = @expect_async ? 'call_async' : 'call'
    return method unless @expected_args

    "#{method} with #{@expected_args.inspect}"
  end

  def received_description
    return 'was not called' if @calls.empty?

    "was called with #{@calls.map(&:inspect).join(', ')}"
  end
end

# Passes when a service or event class declares a schema of that kind.
RSpec::Matchers.define :have_schema do |schema_type|
  match do |klass|
    !klass.schema_for(schema_type).nil?
  end

  failure_message do |klass|
    "expected #{klass.name} to have a #{schema_type} schema defined"
  end

  failure_message_when_negated do |klass|
    "expected #{klass.name} not to have a #{schema_type} schema defined"
  end
end

# Passes for a completed response.
RSpec::Matchers.define :be_completed do
  match do |result|
    @problem = Servus::Testing::OutcomeChecks.completed_problem(result)
    @problem.nil?
  end

  failure_message { @problem }

  failure_message_when_negated do
    'expected a declined response, but it completed'
  end
end

# Passes for a declined response. A name is matched as the reason's full code
# or a group its code sits under, and +kind:+ as its kind, as
# {Servus::Reason#matches?} matches them.
#
# @example
#   expect(result).to be_declined(:"treasury.insufficient_funds").with_data(available: 10)
#   expect(result).to be_declined(kind: :unprocessable).with_message('Too low')
RSpec::Matchers.define :be_declined do |expected_name = nil, kind: nil|
  chain(:with_message) { |message| @expected_message = message }
  chain(:with_data) { |data| @expected_data = data }

  match do |result|
    @problem = Servus::Testing::OutcomeChecks.declined_problem(
      result,
      name: expected_name,
      kind: kind,
      message: @expected_message,
      data: @expected_data,
      data_match: ->(expected_data, actual_data) { values_match?(expected_data, actual_data) }
    )
    @problem.nil?
  end

  failure_message { @problem }
end

# Passes when the block raises a Servus::Error, as an action does for a
# decline it has no handler for.
#
# @example
#   expect { post transfers_path, params: }.to raise_service_error(:"treasury.insufficient_funds")
#   expect { post transfers_path, params: }.to raise_service_error(kind: :not_found)
RSpec::Matchers.define :raise_service_error do |expected_name = nil, kind: nil|
  supports_block_expectations

  # Like raise_error: the block stops at the raise. RSpec lets this matcher
  # be combined with others through .and, but not with a second matcher
  # that also expects a raise.
  def expects_call_stack_jump?
    true
  end

  match do |block|
    @reason = nil

    begin
      block.call
    rescue Servus::Error => e
      @reason = e.reason
    end

    @problem = Servus::Testing::OutcomeChecks.service_error_problem(@reason, name: expected_name, kind: kind)
    @problem.nil?
  end

  failure_message { @problem }
end
# rubocop:enable Metrics/BlockLength
