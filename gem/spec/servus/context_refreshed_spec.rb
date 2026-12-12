# frozen_string_literal: true

require 'spec_helper'
require 'servus/extensions/async'

require 'spec_support/async_context_services'

RSpec.describe Servus::Context, 'with config.default_context, as the context leaves the work', type: :job do
  before do
    Servus::Base.extend(Servus::Extensions::Async::Call)
    [AsyncContext::Probe, AsyncContext::Enqueuer, AsyncContext::Emitter].each { |klass| klass.seen.clear }
  end

  around do |example|
    acting                        = self.acting
    Servus.config.default_context = -> { { actor: acting[:actor], tenant: acting[:tenant], asked_of: self.class.name } }
    example.run
  ensure
    Servus.config.default_context = nil
    Servus::Events::Bus.clear
  end

  let(:acting) { { actor: 'Agent#9', tenant: 'acme' } }
  let(:adapter) { ActiveJob::Base.queue_adapter }

  # The metadata of each :async_context_event emitted during the block.
  def emitted_metadata(&)
    seen     = []
    callback = ->(event) { seen << event.payload[:metadata] }
    ActiveSupport::Notifications.subscribed(callback, 'servus.events.async_context_event', &)
    seen
  end

  def carried
    ActiveJob::Arguments.deserialize([adapter.enqueued_jobs.last['servus_context']]).first
  end

  # Work that began as a request or a job does: its actor is what the default
  # context said then, not something Servus.with_context gave.
  def in_work_begun_by(actor, &)
    described_class.within(correlation_id: 'work-1', actor: actor, &)
  end

  it "says who is acting now in an event's metadata, asked of the emitting service" do
    metadata = emitted_metadata { in_work_begun_by('User#1') { AsyncContext::Emitter.call } }.sole

    expect(metadata).to have_attributes(
      actor: 'Agent#9',
      attributes: { tenant: 'acme', asked_of: 'AsyncContext::Emitter' }
    )
  end

  it 'leaves the context of the work itself as it was' do
    in_work_begun_by('User#1') { AsyncContext::Emitter.call }

    expect(AsyncContext::Emitter.seen.sole).to have_attributes(actor: 'User#1', attributes: {})
  end

  it 'keeps the correlation of the work the event was emitted in' do
    metadata = emitted_metadata { in_work_begun_by('User#1') { AsyncContext::Emitter.call } }.sole

    expect(metadata.correlation_id).to eq('work-1')
  end

  it 'has a job carry who is acting now, asked of the job' do
    in_work_begun_by('User#1') { AsyncContext::Probe.call_async(from: 'request') }

    expect(carried).to include(
      'correlation_id' => 'work-1',
      'actor' => 'Agent#9',
      'attributes' => { 'tenant' => 'acme', 'asked_of' => 'AsyncContext::ProbeJob' }
    )
  end

  context 'when Servus.with_context gave the actor and an attribute' do
    it "keeps them in an event's metadata, and reads the rest again" do
      metadata = emitted_metadata do
        Servus.with_context(actor: 'User#1', tenant: 'umbrella') { AsyncContext::Emitter.call }
      end.sole

      expect(metadata).to have_attributes(
        actor: 'User#1',
        attributes: { tenant: 'umbrella', asked_of: 'AsyncContext::Emitter' }
      )
    end

    it 'keeps them in the context a job carries, and says they were given' do
      Servus.with_context(actor: 'User#1', tenant: 'umbrella') { AsyncContext::Probe.call_async(from: 'request') }

      expect(carried).to include(
        'actor' => 'User#1',
        'attributes' => { 'tenant' => 'umbrella', 'asked_of' => 'AsyncContext::ProbeJob' },
        'given' => %w[actor tenant]
      )
    end

    it 'keeps them in the events of the job that carried them' do
      Servus.with_context(actor: 'User#1', tenant: 'umbrella') { AsyncContext::Emitter.call_async }

      metadata = emitted_metadata do
        ActiveJob::Base.execute(adapter.enqueued_jobs.last.stringify_keys)
      end.sole

      expect(metadata).to have_attributes(actor: 'User#1', attributes: include(tenant: 'umbrella'))
    end
  end

  context 'when it names nobody' do
    let(:acting) { { actor: nil, tenant: nil } }

    it "leaves an event's actor and attributes as the work began with" do
      metadata = emitted_metadata do
        described_class.within(correlation_id: 'work-1', actor: 'User#1', attributes: { tenant: 'umbrella' }) do
          AsyncContext::Emitter.call
        end
      end.sole

      expect(metadata).to have_attributes(actor: 'User#1', attributes: include(tenant: 'umbrella'))
    end

    it "leaves a job's actor as the work began with" do
      in_work_begun_by('User#1') { AsyncContext::Probe.call_async(from: 'request') }

      expect(carried).to include('actor' => 'User#1')
    end
  end

  context 'when a job is made outside any work' do
    it 'has the job carry who is acting, and starts no correlation' do
      AsyncContext::Probe.call_async(from: 'cron')

      expect(carried).to include('actor' => 'Agent#9', 'correlation_id' => nil)
    end

    it 'runs the job in what it carried, correlated by its job id' do
      AsyncContext::Probe.call_async(from: 'cron')
      job            = adapter.enqueued_jobs.last
      acting[:actor] = nil

      ActiveJob::Base.execute(job.stringify_keys)

      expect(AsyncContext::Probe.seen.sole).to have_attributes(actor: 'Agent#9', correlation_id: job['job_id'])
    end
  end
end
