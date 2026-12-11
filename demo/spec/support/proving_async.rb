# frozen_string_literal: true

# =============================================================================
# Helpers for spec/proving/async — recording what crosses the bus
# =============================================================================
#
# The Proving::Async specs follow work through services, events and jobs. They
# need to see each service call (`call.servus`) and each event
# (`Bus.subscribe_all`) with its ids, which is what an app's tracing or audit
# log would see. These helpers subscribe for the length of a block and give
# back what they recorded.
module ProvingAsyncHelpers
  # One service call, as its call.servus notification described it.
  RecordedCall = Struct.new(:service, :id, :causation_id, :correlation_id, :outcome, :response, keyword_init: true)

  # One event, as Bus.subscribe_all yielded it.
  RecordedEvent = Struct.new(:name, :payload, :metadata, keyword_init: true)

  # A call or an event in a causation tree, by its ids.
  TreeNode = Struct.new(:id, :causation_id, :correlation_id, :label)

  # @return [Array<RecordedCall>] the calls made while the block ran
  def record_calls
    calls = []
    subscription = ActiveSupport::Notifications.subscribe("call.servus") do |event|
      payload = event.payload
      calls << RecordedCall.new(**payload.slice(:service, :id, :causation_id, :correlation_id, :outcome, :response))
    end
    yield
    calls
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  # @return [Array<RecordedEvent>] the events emitted while the block ran
  def record_events
    events = []
    subscription = Servus::Events::Bus.subscribe_all do |name, payload, metadata|
      events << RecordedEvent.new(name: name, payload: payload, metadata: metadata)
    end
    yield
    events
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  # The context a serialized job carries, read back as the worker reads it.
  # It is serialized as ActiveJob serializes arguments.
  def job_context(job_data)
    ActiveJob::Arguments.deserialize([job_data["servus_context"]]).first.to_h
  end

  # Runs a job the way a real queue backend does: its serialized form is
  # written to JSON and read back before ActiveJob executes it. The :test
  # adapter keeps the serialized Hash in memory, so a value that does not
  # survive JSON still looks fine there.
  #
  # @param job_data [Hash] an entry of the :test adapter's enqueued_jobs
  def execute_as_a_worker_would(job_data)
    ActiveJob::Base.execute(JSON.parse(JSON.generate(job_data)))
  end

  # Changes Servus.config for the block and puts every setting it touched
  # back afterwards.
  def with_servus_config(**settings)
    previous = settings.keys.to_h { |key| [key, Servus.config.public_send(key)] }
    settings.each { |key, value| Servus.config.public_send(:"#{key}=", value) }
    yield
  ensure
    previous&.each { |key, value| Servus.config.public_send(:"#{key}=", value) }
  end
end

# `expect { }.to not_emit_event(:a).and not_emit_event(:b)`: a negated
# matcher can be compounded, `not_to ... .and` cannot.
RSpec::Matchers.define_negated_matcher :not_emit_event, :emit_event
RSpec::Matchers.define_negated_matcher :not_have_enqueued_job, :have_enqueued_job

RSpec.configure do |config|
  config.include ProvingAsyncHelpers, file_path: %r{spec/proving/async}
end
