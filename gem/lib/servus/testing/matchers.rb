# frozen_string_literal: true

# rubocop:disable Metrics/BlockLength
require 'rspec/expectations'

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
RSpec::Matchers.define :emit_event do |_event_class_or_symbol|
  supports_block_expectations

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
    @captured_events = capture_events(&block)
    @event_name      = event_name_of(expected)

    @named_events   = @captured_events.select { |event| event[:name] == @event_name }
    @matching_event = @named_events.find { |event| servus_event_matches?(event) }

    !@matching_event.nil?
  end

  # Runs the block and returns the events it emitted. Every emitted event
  # publishes a +servus.events.<name>+ notification.
  def capture_events
    events = []

    subscription = ActiveSupport::Notifications.subscribe(/^servus\.events\./) do |*, data|
      metadata = data[:metadata]
      events << {
        name: metadata.name,
        payload: data.except(:metadata),
        metadata: metadata
      }
    end

    yield
    events
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription) if subscription
  end

  # The matcher's argument is a symbol or an Event class.
  def event_name_of(event_class_or_symbol)
    if event_class_or_symbol.is_a?(Symbol)
      event_class_or_symbol
    else
      event_class_or_symbol.event_name
    end
  end

  # True when the event matches both +with+ and +with_metadata+, each only
  # when it was given.
  def servus_event_matches?(event)
    unless @expected_payload.nil?
      payload_matcher = RSpec::Matchers::BuiltIn::Match.new(@expected_payload)
      return false unless payload_matcher.matches?(event[:payload])
    end

    unless @expected_metadata.nil?
      metadata_matcher = RSpec::Matchers::BuiltIn::Match.new(@expected_metadata)
      return false unless metadata_matcher.matches?(event[:metadata].to_h)
    end

    true
  end

  failure_message do
    if @named_events.empty?
      emitted_names = @captured_events.map { |event| event[:name] }

      "expected event :#{@event_name} to be emitted, but it was not.\n" \
        "Emitted: #{emitted_names}"
    else
      expected = { payload: @expected_payload, metadata: @expected_metadata }.compact
      got      = @named_events.map do |event|
        "  payload: #{event[:payload].inspect}, metadata: #{event[:metadata].to_h.inspect}"
      end

      "expected event :#{@event_name} to match #{expected.inspect}, got:\n#{got.join("\n")}"
    end
  end

  failure_message_when_negated do
    "expected event :#{@event_name} not to be emitted, but it was.\n" \
      "Payload: #{@matching_event[:payload].inspect}"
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
    @calls = record_calls(expected)
    block.call
    @calls.any? { |args| @expected_args.nil? || values_match?(@expected_args, args) }
  end

  failure_message do
    "expected #{service_class} to receive #{call_description}, but it #{received_description}"
  end

  failure_message_when_negated do
    "expected #{service_class} not to receive #{call_description}, but it #{received_description}"
  end

  # Records the arguments of each call, in the array it returns.
  def record_calls(service_class)
    calls = []

    if @expect_async
      record_async_calls(service_class, calls)
    else
      record_sync_calls(service_class, calls)
    end

    calls
  end

  # A call runs the service as usual, so the caller gets its real response.
  def record_sync_calls(service_class, calls)
    allow(service_class).to receive(:call).and_wrap_original do |original, **args|
      calls << args
      original.call(**args)
    end
  end

  # An async call is stubbed, so no job is enqueued. Both call_async and
  # set(...).call_async enqueue through enqueue_async.
  def record_async_calls(service_class, calls)
    allow(service_class).to receive(:enqueue_async) do |args, _options|
      calls << args
      nil
    end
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
    @result = result
    result.is_a?(Servus::Response) && result.completed?
  end

  failure_message do
    if @result.is_a?(Servus::Response)
      "expected a completed response, but it declined with reason: #{@result.reason&.message}"
    else
      "expected a Servus::Response, got #{@result.class}"
    end
  end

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
    @result  = result
    @problem = problem_with(result, expected_name, kind)
    @problem.nil?
  end

  failure_message { @problem }

  # The first thing about the response that doesn't match, as a failure
  # message, or nil when it all matches.
  def problem_with(result, expected_name, kind)
    return "expected a Servus::Response, got #{result.class}" unless result.is_a?(Servus::Response)
    return 'expected a declined response, but it completed' if result.completed?

    reason = result.reason
    identity_problem(reason, expected_name, kind) || content_problem(reason)
  end

  # Checks the reason's code and kind.
  def identity_problem(reason, expected_name, kind)
    actual = "got code #{reason.code.inspect} (kind #{reason.kind.inspect})"

    if expected_name && !reason.matches?(expected_name)
      "expected a decline matching #{expected_name.inspect}, #{actual}"
    elsif kind && !reason.matches?(kind:)
      "expected a decline of kind #{kind.inspect}, #{actual}"
    end
  end

  # Checks the reason's message and data, when +with_message+ or +with_data+
  # was given.
  def content_problem(reason)
    if @expected_message && reason.message != @expected_message
      "expected reason message #{@expected_message.inspect}, got #{reason.message.inspect}"
    elsif @expected_data && !values_match?(@expected_data, reason.to_h[:data])
      "expected reason data #{@expected_data.inspect}, got #{reason.data.inspect}"
    end
  end
end

# Passes when the block raises a Servus::Error, as an action does for a
# decline it has no handler for.
#
# @example
#   expect { post transfers_path, params: }.to raise_service_error(:"treasury.insufficient_funds")
#   expect { post transfers_path, params: }.to raise_service_error(kind: :not_found)
RSpec::Matchers.define :raise_service_error do |expected_name = nil, kind: nil|
  supports_block_expectations

  # Like raise_error: the block stops at the raise, so RSpec refuses to
  # combine this matcher with .and, where every later matcher would see
  # nothing happen.
  def expects_call_stack_jump?
    true
  end

  match do |block|
    block.call
    false
  rescue Servus::Error => e
    @reason = e.reason
    next false if expected_name && !@reason.matches?(expected_name)
    next false if kind && !@reason.matches?(kind:)

    true
  end

  failure_message do
    expected = +''
    expected << " matching #{expected_name.inspect}" if expected_name
    expected << " of kind #{kind.inspect}" if kind

    actual = if @reason
               "#{@reason.code.inspect} (kind #{@reason.kind.inspect}) was raised"
             else
               'nothing was raised'
             end

    "expected a Servus::Error#{expected} to be raised, but #{actual}"
  end
end
# rubocop:enable Metrics/BlockLength
