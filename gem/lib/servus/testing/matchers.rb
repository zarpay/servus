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
RSpec::Matchers.define :emit_event do |event_class_or_symbol|
  supports_block_expectations

  chain :with do |payload|
    @expected_payload = payload
  end

  # Matches the event's metadata (Servus::Events::Metadata#to_h): actor,
  # attributes, service, correlation_id and the rest.
  chain :with_metadata do |metadata|
    @expected_metadata = metadata
  end

  match do |block|
    @captured_events = []

    # Every emitted event publishes a +servus.events.<name>+ notification.
    subscription = ActiveSupport::Notifications.subscribe(/^servus\.events\./) do |*, data|
      metadata = data[:metadata]
      @captured_events << {
        name: metadata.name,
        payload: data[:payload],
        metadata: metadata
      }
    end

    block.call

    @event_name = if event_class_or_symbol.is_a?(Symbol)
                    event_class_or_symbol
                  else
                    event_class_or_symbol.event_name
                  end

    @named_events   = @captured_events.select { |event| event[:name] == @event_name }
    @matching_event = @named_events.find { |event| servus_event_matches?(event) }
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription) if subscription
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

  match do |block|
    @calls = record_calls(service_class)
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

# Passes for a success response.
RSpec::Matchers.define :be_service_success do
  match do |result|
    @result = result
    result.is_a?(Servus::Response) && result.success?
  end

  failure_message do
    if @result.is_a?(Servus::Response)
      "expected a successful response, but got failure with error: #{@result.error&.message}"
    else
      "expected a Servus::Response, got #{@result.class}"
    end
  end

  failure_message_when_negated do
    'expected a failure response, but got success'
  end
end

# Passes for a failure response. A name is matched as the error's full code
# or a group its code sits under, and +kind:+ as its kind, as
# {Servus::Error#matches?} matches them.
#
# @example
#   expect(result).to be_service_failure(:"treasury.insufficient_funds").with_data(available: 10)
#   expect(result).to be_service_failure(kind: :unprocessable).with_message('Too low')
RSpec::Matchers.define :be_service_failure do |expected_name = nil, kind: nil|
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
    return 'expected a failure response, but got success' if result.success?

    error = result.error
    identity_problem(error, expected_name, kind) || content_problem(error)
  end

  # Checks the error's code and kind.
  def identity_problem(error, expected_name, kind)
    actual = "got code #{error.code.inspect} (kind #{error.kind.inspect})"

    if expected_name && !error.matches?(expected_name)
      "expected a failure matching #{expected_name.inspect}, #{actual}"
    elsif kind && !error.matches?(kind:)
      "expected a failure of kind #{kind.inspect}, #{actual}"
    end
  end

  # Checks the error's message and data, when +with_message+ or +with_data+
  # was given.
  def content_problem(error)
    if @expected_message && error.message != @expected_message
      "expected error message #{@expected_message.inspect}, got #{error.message.inspect}"
    elsif @expected_data && !values_match?(@expected_data, error.to_h[:data])
      "expected error data #{@expected_data.inspect}, got #{error.data.inspect}"
    end
  end
end

# Passes when the block raises a Servus::Failure, as an action does for a
# failure it has no handler for.
#
# @example
#   expect { post transfers_path, params: }.to raise_service_failure(:"treasury.insufficient_funds")
#   expect { post transfers_path, params: }.to raise_service_failure(kind: :not_found)
RSpec::Matchers.define :raise_service_failure do |expected_name = nil, kind: nil|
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
  rescue Servus::Failure => e
    @error = e.error
    next false if expected_name && !@error.matches?(expected_name)
    next false if kind && !@error.matches?(kind:)

    true
  end

  failure_message do
    expected = +''
    expected << " matching #{expected_name.inspect}" if expected_name
    expected << " of kind #{kind.inspect}" if kind

    actual = if @error
               "#{@error.code.inspect} (kind #{@error.kind.inspect}) was raised"
             else
               'nothing was raised'
             end

    "expected a Servus::Failure#{expected} to be raised, but #{actual}"
  end
end
# rubocop:enable Metrics/BlockLength
