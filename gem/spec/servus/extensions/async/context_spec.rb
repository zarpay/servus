# frozen_string_literal: true

require 'spec_helper'
require 'servus/extensions/async/ext'

# Services with real constants, so their jobs have names to serialize.
module AsyncContext
  # Records the context each run sees.
  class Probe < Servus::Base
    class << self
      def seen = (@seen ||= [])
    end

    def initialize(**) = super()

    def call
      self.class.seen << Servus.context
      success({})
    end
  end

  # Enqueues Probe from inside a call, and records its own context.
  class Enqueuer < Servus::Base
    class << self
      def seen = (@seen ||= [])
    end

    def call
      self.class.seen << Servus.context
      Probe.call_async(from: 'enqueuer')
      success({})
    end
  end

  # Emits :async_context_event, whose handler enqueues Probe.
  class Emitter < Servus::Base
    class << self
      def seen = (@seen ||= [])
    end

    emits :async_context_event, on: :success

    def call
      self.class.seen << Servus.context
      success({ vault_id: 1 })
    end
  end
end

RSpec.describe 'Servus::Context through async jobs', type: :job do
  before do
    Servus::Base.extend(Servus::Extensions::Async::Call)
    [AsyncContext::Probe, AsyncContext::Enqueuer, AsyncContext::Emitter].each { |klass| klass.seen.clear }
  end

  after { Servus::Events::Bus.clear }

  let(:adapter) { ActiveJob::Base.queue_adapter }

  # Runs every enqueued job as a worker would: from its serialized form.
  def perform_enqueued_jobs
    jobs = adapter.enqueued_jobs.dup
    adapter.enqueued_jobs.clear
    jobs.each { |job_data| ActiveJob::Base.execute(job_data.stringify_keys) }
  end

  def probe_context = AsyncContext::Probe.seen.sole

  context 'when a service enqueues a job' do
    before do
      Servus.with_context(actor: 'User#1', tenant: 'acme') { AsyncContext::Enqueuer.call }
    end

    let(:enqueuer_context) { AsyncContext::Enqueuer.seen.sole }

    it 'serializes the context with the enqueuing call as its cause' do
      expect(adapter.enqueued_jobs.sole['servus_context'])
        .to eq('correlation_id' => enqueuer_context.correlation_id, 'causation_id' => enqueuer_context.call_id,
               'actor' => 'User#1', 'attributes' => { 'tenant' => 'acme' })
    end

    it 'runs the service in the same correlation, with the same actor and attributes' do
      perform_enqueued_jobs

      expect(probe_context).to have_attributes(correlation_id: enqueuer_context.correlation_id,
                                               actor: 'User#1', attributes: { tenant: 'acme' })
    end

    it 'names the enqueuing call as the cause' do
      perform_enqueued_jobs

      expect(probe_context.causation_id).to eq(enqueuer_context.call_id)
    end

    it 'gives the call in the job a fresh call id' do
      perform_enqueued_jobs

      expect(probe_context.call_id).to be_a(String)
      expect(probe_context.call_id).not_to eq(enqueuer_context.call_id)
    end

    it 'leaves the worker context as it was after the job' do
      Servus.with_context(actor: 'worker') { perform_enqueued_jobs }

      expect(Servus.context).to have_attributes(actor: nil, correlation_id: nil, causation_id: nil)
    end

    it 'publishes call.servus for the job call under the same correlation' do
      payloads = []
      callback = ->(event) { payloads << event.payload }
      ActiveSupport::Notifications.subscribed(callback, 'call.servus') { perform_enqueued_jobs }

      expect(payloads.sole).to include(service: AsyncContext::Probe, correlation_id: enqueuer_context.correlation_id,
                                       parent_call_id: nil)
    end
  end

  context 'when a job is enqueued outside any call' do
    it 'carries the actor, attributes and the correlation of the with_context block' do
      Servus.with_context(actor: 'User#2', correlation_id: 'req-9', tenant: 'acme') do
        AsyncContext::Probe.call_async(from: 'outside')
      end

      perform_enqueued_jobs

      expect(probe_context).to have_attributes(actor: 'User#2', attributes: { tenant: 'acme' }, causation_id: nil,
                                               correlation_id: 'req-9')
    end

    it 'starts a correlation when it runs, if it was enqueued with none' do
      AsyncContext::Probe.call_async(from: 'nowhere')

      perform_enqueued_jobs

      expect(probe_context.correlation_id).to match(/\A[0-9a-f-]{36}\z/)
    end
  end

  context 'with config.default_context' do
    around do |example|
      Servus.config.default_context = -> { { actor: "job:#{self.class.name}", source: 'scheduler' } }
      example.run
    ensure
      Servus.config.default_context = nil
    end

    it 'runs a job enqueued outside any context in the default context, correlated by its job id' do
      AsyncContext::Probe.call_async(from: 'cron')
      job_id = adapter.enqueued_jobs.sole['job_id']

      perform_enqueued_jobs

      expect(probe_context).to have_attributes(actor: 'job:AsyncContext::ProbeJob', attributes: { source: 'scheduler' },
                                               correlation_id: job_id)
    end

    it 'keeps the context a job carried, without running the lambda' do
      Servus.with_context(actor: 'User#5') { AsyncContext::Probe.call_async(from: 'request') }

      perform_enqueued_jobs

      expect(probe_context).to have_attributes(actor: 'User#5', attributes: {})
    end
  end

  context 'when an event handler enqueues a job' do
    let(:metadata) { [] }

    before do
      stub_const('AsyncContextEvent', Class.new(Servus::Event) do
        event_name :async_context_event

        enqueue(AsyncContext::Probe) { |payload| { vault_id: payload[:vault_id] } }
      end)
      seen = metadata
      subscription = Servus::Events::Bus.subscribe_all { |*, meta| seen << meta }

      Servus.with_context(actor: 'User#3') { AsyncContext::Emitter.call }
      ActiveSupport::Notifications.unsubscribe(subscription)
    end

    it 'names the event as the cause' do
      perform_enqueued_jobs

      expect(probe_context.causation_id).to eq(metadata.sole.id)
      expect(metadata.sole.causation_id).to eq(AsyncContext::Emitter.seen.sole.call_id)
    end

    it 'keeps the correlation and the actor of the emitting call' do
      perform_enqueued_jobs

      expect(probe_context).to have_attributes(correlation_id: AsyncContext::Emitter.seen.sole.correlation_id,
                                               actor: 'User#3')
    end
  end

  describe 'a job built without a context' do
    it 'runs its service in the current context' do
      job = AsyncContext::Probe.servus_job_class.new
      job.servus_context = nil

      Servus.with_context(actor: 'User#4') { job.perform }

      expect(probe_context.actor).to eq('User#4')
    end

    it 'reads back serialized data that has no servus_context' do
      data = AsyncContext::Probe.servus_job_class.new.serialize.except('servus_context')

      ActiveJob::Base.execute(data)

      expect(probe_context.causation_id).to be_nil
    end
  end
end
