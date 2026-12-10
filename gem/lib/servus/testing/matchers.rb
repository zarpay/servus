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
#     .with_metadata(hash_including(actor: "gid://app/User/1", subject: 42))
RSpec::Matchers.define :emit_event do |event_class_or_symbol|
  supports_block_expectations

  chain :with do |payload|
    @expected_payload = payload
  end

  # Matches the event's metadata (Servus::Events::Metadata#to_h): actor,
  # attributes, subject, service, correlation_id and the rest.
  chain :with_metadata do |metadata|
    @expected_metadata = metadata
  end

  match do |block|
    @captured_events = []

    subscription = ActiveSupport::Notifications.subscribe(/^servus\.events\./) do |*, data|
      @captured_events << { name: data[:metadata].name, payload: data[:payload], metadata: data[:metadata] }
    end

    block.call

    @event_name = if event_class_or_symbol.is_a?(Symbol)
                    event_class_or_symbol
                  else
                    event_class_or_symbol.event_name
                  end

    @named_events   = @captured_events.select { |e| e[:name] == @event_name }
    @matching_event = @named_events.find { |e| servus_event_matches?(e) }
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription) if subscription
  end

  define_method(:servus_event_matches?) do |event|
    (@expected_payload.nil? ||
      RSpec::Matchers::BuiltIn::Match.new(@expected_payload).matches?(event[:payload])) &&
      (@expected_metadata.nil? ||
        RSpec::Matchers::BuiltIn::Match.new(@expected_metadata).matches?(event[:metadata].to_h))
  end

  failure_message do
    if @named_events.empty?
      "expected event :#{@event_name} to be emitted, but it was not.\n" \
        "Emitted: #{@captured_events.map { |e| e[:name] }}"
    else
      expected = { payload: @expected_payload, metadata: @expected_metadata }.compact
      "expected event :#{@event_name} to match #{expected.inspect}, got:\n" +
        @named_events.map { |e| "  payload: #{e[:payload].inspect}, metadata: #{e[:metadata].to_h.inspect}" }.join("\n")
    end
  end

  failure_message_when_negated do
    "expected event :#{@event_name} not to be emitted, but it was.\n" \
      "Payload: #{@matching_event[:payload].inspect}"
  end
end

# Passes when the block calls the service.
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

  # Stubs the call, so the service does not run, and records its arguments.
  # Both call_async and set(...).call_async enqueue through enqueue_async.
  def record_calls(service_class)
    calls = []
    if @expect_async
      allow(service_class).to receive(:enqueue_async) { |args, _options| calls << args and nil }
    else
      allow(service_class).to receive(:call) { |**args| calls << args and nil }
    end
    calls
  end

  def call_description
    method = @expect_async ? 'call_async' : 'call'
    @expected_args ? "#{method} with #{@expected_args.inspect}" : method
  end

  def received_description
    @calls.empty? ? 'was not called' : "was called with #{@calls.map(&:inspect).join(', ')}"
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

  def problem_with(result, expected_name, kind)
    return "expected a Servus::Response, got #{result.class}" unless result.is_a?(Servus::Response)
    return 'expected a failure response, but got success' if result.success?

    error = result.error
    identity_problem(error, expected_name, kind) || content_problem(error)
  end

  def identity_problem(error, expected_name, kind)
    actual = "got code #{error.code.inspect} (kind #{error.kind.inspect})"

    if expected_name && !error.matches?(expected_name)
      "expected a failure matching #{expected_name.inspect}, #{actual}"
    elsif kind && !error.matches?(kind:)
      "expected a failure of kind #{kind.inspect}, #{actual}"
    end
  end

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

  match do |block|
    block.call
    false
  rescue Servus::Failure => e
    @error = e.error
    (expected_name.nil? || @error.matches?(expected_name)) && (kind.nil? || @error.matches?(kind:))
  end

  failure_message do
    expected = [(" matching #{expected_name.inspect}" if expected_name), (" of kind #{kind.inspect}" if kind)].join
    actual   = @error ? "#{@error.code.inspect} (kind #{@error.kind.inspect}) was raised" : 'nothing was raised'

    "expected a Servus::Failure#{expected} to be raised, but #{actual}"
  end
end
# rubocop:enable Metrics/BlockLength
