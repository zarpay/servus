# frozen_string_literal: true

require 'spec_helper'
require 'spec_support/memory_database'
require 'servus/extensions/async/ext'

MemoryDatabase.connect!
ActiveRecord::Migration.suppress_messages do
  ActiveRecord::Schema.define do
    create_table :after_commit_vaults, force: true do |t|
      t.string :name
    end
  end
end

class AfterCommitVault < ActiveRecord::Base; end

# Emits :vault_sealed from inside a call, so the event has a correlation and a cause.
class AfterCommitSeal < Servus::Base
  emits :vault_sealed, on: :success

  def initialize(vault_id:) = @vault_id = vault_id

  def call = success({ vault_id: @vault_id })
end

# Handles :vault_sealed.
class AfterCommitHandler < Servus::Base
  def initialize(**) = super()
  def call = success({})
end

RSpec.describe 'Events emitted in a database transaction', type: :job do
  let(:dispatched) { [] }

  around do |example|
    seen = dispatched
    subscription = Servus::Events::Bus.subscribe_all { |name, payload, metadata| seen << [name, payload, metadata] }
    example.run
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
    Servus::Events::Bus.clear
  end

  before do
    Servus::Base.extend(Servus::Extensions::Async::Call)
    stub_const('VaultSealed', Class.new(Servus::Event) do
      event_name :vault_sealed
      subject :vault_id

      enqueue(AfterCommitHandler) { |payload| { vault_id: payload[:vault_id] } }
    end)
  end

  def emit(vault_id = 1) = VaultSealed.emit({ vault_id: })

  it 'dispatches immediately outside a transaction' do
    emit

    expect(dispatched.size).to eq(1)
  end

  it 'waits for the commit, then dispatches once' do
    during = nil

    ActiveRecord::Base.transaction do
      AfterCommitVault.create!(name: 'north')
      emit
      during = dispatched.size
    end

    expect(during).to eq(0)
    expect(dispatched.size).to eq(1)
  end

  it 'waits for the outermost transaction to commit' do
    after_inner = nil

    ActiveRecord::Base.transaction do
      ActiveRecord::Base.transaction(requires_new: true) { emit }
      after_inner = dispatched.size
    end

    expect(after_inner).to eq(0)
    expect(dispatched.size).to eq(1)
  end

  it 'never dispatches when the transaction rolls back' do
    ActiveRecord::Base.transaction do
      emit
      raise ActiveRecord::Rollback
    end

    expect(dispatched).to be_empty
  end

  it 'never dispatches when the transaction is abandoned by an exception' do
    expect do
      ActiveRecord::Base.transaction do
        emit
        raise ArgumentError, 'abandoned'
      end
    end.to raise_error(ArgumentError)

    expect(dispatched).to be_empty
  end

  it 'enqueues no handler jobs for a rolled back event' do
    ActiveRecord::Base.transaction do
      emit
      raise ActiveRecord::Rollback
    end

    expect(ActiveJob::Base.queue_adapter.enqueued_jobs).to be_empty
  end

  it 'still validates the payload at emit time' do
    expect { ActiveRecord::Base.transaction { VaultSealed.emit({ vault_id: Time.now }) } }
      .to raise_error(Servus::Events::Errors::InvalidPayloadError)
  end

  it 'keeps the metadata taken at emit time, in the emitter context' do
    occurred_before_commit = nil

    ActiveRecord::Base.transaction do
      Servus.with_context(actor: 'User#1', tenant: 'acme') { emit(7) }
      occurred_before_commit = Time.now.utc
    end

    _, payload, metadata = dispatched.sole
    expect(payload).to eq({ vault_id: 7 })
    expect(metadata).to have_attributes(actor: 'User#1', attributes: { tenant: 'acme' }, subject: 7)
    expect(metadata.occurred_at).to be <= occurred_before_commit
  end

  context 'when a service emits in a transaction around its call' do
    let(:call_context) { [] }

    before do
      seen = call_context
      subscription = ActiveSupport::Notifications.subscribe('call.servus') do |event|
        seen << event.payload if event.payload[:service] == AfterCommitSeal
      end
      ActiveRecord::Base.transaction { AfterCommitSeal.call(vault_id: 3) }
      ActiveSupport::Notifications.unsubscribe(subscription)
    end

    it 'names the emitting call as the cause, though the call has returned' do
      expect(dispatched.sole.last).to have_attributes(causation_id: call_context.sole[:call_id],
                                                      correlation_id: call_context.sole[:correlation_id],
                                                      service: 'AfterCommitSeal')
    end

    it 'enqueues handler jobs carrying the event id as their cause, in the call correlation' do
      job = ActiveJob::Base.queue_adapter.enqueued_jobs.sole

      expect(job['servus_context']).to include('causation_id' => dispatched.sole.last.id,
                                               'correlation_id' => call_context.sole[:correlation_id])
    end
  end
end
