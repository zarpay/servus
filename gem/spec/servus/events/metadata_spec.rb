# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Events::Metadata do
  let(:uuid) { /\A[0-9a-f-]{36}\z/ }
  let(:received) { [] }

  around do |example|
    seen = received
    subscription = Servus::Events::Bus.subscribe_all { |_name, payload, metadata| seen << [payload, metadata] }
    example.run
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
    Servus::Events::Bus.clear
  end

  def metadata = received.sole.last

  let(:call_contexts) { [] }

  let(:emitting_service) do
    contexts = call_contexts
    stub_const('OpenVault', Class.new(Servus::Base) do
      emits :vault_opened, on: :success

      define_method(:initialize) { |vault_id:| @vault_id = vault_id }
      define_method(:call) do
        contexts << Servus.context
        success({ vault_id: @vault_id, owner_id: 3 })
      end
    end)
  end

  before do
    stub_const('VaultOpened', Class.new(Servus::Event) do
      event_name :vault_opened
      subject :vault_id
    end)
  end

  it 'is a Data with the documented members' do
    expect(described_class.members)
      .to eq(%i[id name occurred_at correlation_id causation_id actor attributes subject service])
  end

  context 'when a service emits the event' do
    before do
      Servus.with_context(actor: 'User#9', tenant: 'acme') { emitting_service.call(vault_id: 42) }
    end

    it 'has its own id and the event name' do
      expect(metadata).to have_attributes(id: a_string_matching(uuid), name: :vault_opened)
    end

    it 'records when it occurred, in UTC' do
      expect(metadata.occurred_at).to be_within(5).of(Time.now.utc)
      expect(metadata.occurred_at).to be_utc
    end

    it 'shares the correlation of the emitting call' do
      expect(metadata.correlation_id).to eq(call_contexts.sole.correlation_id)
    end

    it 'names the emitting call as its cause' do
      expect(metadata.causation_id).to eq(call_contexts.sole.call_id)
    end

    it 'carries the actor and attributes' do
      expect(metadata).to have_attributes(actor: 'User#9', attributes: { tenant: 'acme' })
    end

    it "takes the subject from the payload key the event's subject names" do
      expect(metadata.subject).to eq(42)
    end

    it 'names the emitting service' do
      expect(metadata.service).to eq('OpenVault')
    end

    it 'is never part of the payload' do
      expect(received.sole.first).to eq({ vault_id: 42, owner_id: 3 })
    end
  end

  context 'when the event is emitted outside any call' do
    before { VaultOpened.emit({ 'vault_id' => 'v-1' }) }

    it 'starts a correlation of its own and has no cause or service' do
      expect(metadata).to have_attributes(correlation_id: a_string_matching(uuid), causation_id: nil, service: nil)
      expect(metadata.correlation_id).not_to eq(metadata.id)
    end

    it 'reads the subject from a String key too' do
      expect(metadata.subject).to eq('v-1')
    end

    it 'has no actor and empty attributes' do
      expect(metadata).to have_attributes(actor: nil, attributes: {})
    end
  end

  it 'has no subject when the event declares none' do
    stub_const('Plain', Class.new(Servus::Event) { event_name :plain_event })

    Plain.emit({ vault_id: 1 })

    expect(metadata.subject).to be_nil
  end

  it 'has no subject when the payload lacks the key' do
    VaultOpened.emit({ other: 1 })

    expect(metadata.subject).to be_nil
  end

  it 'gives every emission its own id' do
    2.times { VaultOpened.emit({ vault_id: 1 }) }

    expect(received.map { |_, meta| meta.id }.uniq.size).to eq(2)
  end
end
