# frozen_string_literal: true

require 'spec_helper'
require 'servus/extensions/async'

require 'spec_support/async_context_services'

RSpec.describe Servus::Context, 'with config.live_context', type: :job do
  before do
    Servus::Base.extend(Servus::Extensions::Async::Call)
    [AsyncContext::Probe, AsyncContext::Enqueuer, AsyncContext::Emitter].each { |klass| klass.seen.clear }
  end

  around do |example|
    acting                     = self.acting
    Servus.config.live_context = -> { { actor: acting[:actor], tenant: acting[:tenant], asked_of: self.class.name } }
    example.run
  ensure
    Servus.config.live_context = nil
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

  it "says who is acting now in an event's metadata, asked of the emitting service" do
    metadata = emitted_metadata { Servus.with_context(actor: 'User#1') { AsyncContext::Emitter.call } }.sole

    expect(metadata).to have_attributes(
      actor: 'Agent#9',
      attributes: { tenant: 'acme', asked_of: 'AsyncContext::Emitter' }
    )
  end

  it 'leaves the context of the work itself as it was' do
    Servus.with_context(actor: 'User#1') { AsyncContext::Emitter.call }

    expect(AsyncContext::Emitter.seen.sole).to have_attributes(actor: 'User#1', attributes: {})
  end

  it 'keeps the correlation of the work the event was emitted in' do
    metadata = emitted_metadata { Servus.with_context(actor: 'User#1') { AsyncContext::Emitter.call } }.sole

    expect(metadata.correlation_id).to eq(AsyncContext::Emitter.seen.sole.correlation_id)
  end

  it 'has a job carry who is acting now, asked of the job' do
    Servus.with_context(actor: 'User#1') { AsyncContext::Probe.call_async(from: 'request') }

    expect(carried).to include(
      'actor' => 'Agent#9',
      'attributes' => { 'tenant' => 'acme', 'asked_of' => 'AsyncContext::ProbeJob' }
    )
  end

  context 'when it names nobody' do
    let(:acting) { { actor: nil, tenant: nil } }

    it "leaves an event's actor and attributes as the context has them" do
      metadata = emitted_metadata do
        Servus.with_context(actor: 'User#1', tenant: 'umbrella') { AsyncContext::Emitter.call }
      end.sole

      expect(metadata).to have_attributes(actor: 'User#1', attributes: include(tenant: 'umbrella'))
    end

    it "leaves a job's actor as the context has it" do
      Servus.with_context(actor: 'User#1') { AsyncContext::Probe.call_async(from: 'request') }

      expect(carried).to include('actor' => 'User#1')
    end
  end
end
