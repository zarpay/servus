# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Context do
  # A service that records the context it runs in, and optionally calls another.
  def probe(name, inner: nil)
    seen = contexts
    stub_const(name, Class.new(Servus::Base) do
      define_method(:call) do
        seen << Servus.context
        inner&.call
        success({})
      end
    end)
  end

  let(:contexts) { [] }
  let(:uuid) { /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/ }

  describe 'outside any call or with_context' do
    it 'is empty' do
      expect(Servus.context).to have_attributes(correlation_id: nil, causation_id: nil, call_id: nil,
                                                actor: nil, attributes: {})
    end

    it 'is what Servus::Context.current returns' do
      expect(Servus.context).to be(described_class.current)
    end

    it 'is frozen' do
      expect(Servus.context).to be_frozen
      expect(Servus.context.attributes).to be_frozen
    end
  end

  describe 'Servus.with_context' do
    it 'sets the actor and attributes inside the block' do
      Servus.with_context(actor: 'User#1', tenant: 'acme') do
        expect(Servus.context.actor).to eq('User#1')
        expect(Servus.context.attributes).to eq({ tenant: 'acme' })
      end
    end

    it 'returns what the block returns' do
      expect(Servus.with_context(actor: 'a') { :done }).to eq(:done)
    end

    it 'restores the surrounding context afterwards, also when the block raises' do
      expect { Servus.with_context(actor: 'a') { raise 'boom' } }.to raise_error('boom')

      expect(Servus.context.actor).to be_nil
      expect(Servus.context.attributes).to eq({})
    end

    it 'merges attributes with the surrounding ones' do
      Servus.with_context(tenant: 'acme', region: 'eu') do
        Servus.with_context(region: 'us', request_id: 'r1') do
          expect(Servus.context.attributes).to eq({ tenant: 'acme', region: 'us', request_id: 'r1' })
        end

        expect(Servus.context.attributes).to eq({ tenant: 'acme', region: 'eu' })
      end
    end

    it 'replaces the actor when given one, and keeps it when not' do
      Servus.with_context(actor: 'User#1') do
        Servus.with_context(actor: 'User#2') { expect(Servus.context.actor).to eq('User#2') }
        Servus.with_context(tenant: 'acme') { expect(Servus.context.actor).to eq('User#1') }
        Servus.with_context(actor: nil) { expect(Servus.context.actor).to be_nil }
      end
    end

    it 'accepts plain JSON data' do
      expect do
        Servus.with_context(actor: { 'type' => 'User', id: 1 }, tags: ['a', :b], score: 1.5, ok: true, none: nil) do
          :ran
        end
      end.not_to raise_error
    end

    it 'rejects an actor that is not plain data' do
      expect { Servus.with_context(actor: Object.new) { :ran } }
        .to raise_error(ArgumentError, %r{plain JSON data; /actor is Object})
    end

    it 'rejects an attribute that is not plain data, naming where it sits' do
      expect { Servus.with_context(request: { at: Time.now }) { :ran } }
        .to raise_error(ArgumentError, %r{/attributes/request/at is Time})
    end

    it 'leaves the context untouched when it rejects a value' do
      Servus.with_context(actor: 'User#1') do
        expect { Servus.with_context(actor: Object.new) { :ran } }.to raise_error(ArgumentError)
        expect(Servus.context.actor).to eq('User#1')
      end
    end

    it 'starts a correlation for its block' do
      Servus.with_context(actor: 'a') do
        expect(Servus.context.correlation_id).to match(uuid)
      end
      expect(Servus.context.correlation_id).to be_nil
    end

    it 'uses a correlation_id given to it as given' do
      Servus.with_context(correlation_id: 'req-1') do
        expect(Servus.context.correlation_id).to eq('req-1')
        expect(Servus.context.attributes).not_to have_key(:correlation_id)
      end
    end

    it 'keeps the surrounding correlation when nested' do
      Servus.with_context(correlation_id: 'req-1') do
        Servus.with_context(actor: 'User#2', tenant: 'acme') do
          expect(Servus.context.correlation_id).to eq('req-1')
        end
      end
    end

    it 'gives every service called in one block the same correlation' do
      service = probe('Probe')
      Servus.with_context(actor: 'User#1') do
        service.call
        service.call
      end

      expect(contexts.map(&:correlation_id).uniq.size).to eq(1)
      expect(contexts.map(&:call_id).uniq.size).to eq(2)
    end

    it 'gives calls in a block with correlation_id: that id' do
      Servus.with_context(correlation_id: 'req-1') { probe('Probe').call }

      expect(contexts.sole.correlation_id).to eq('req-1')
    end

    it 'requires a block' do
      expect { Servus.with_context(actor: 'a') }.to raise_error(ArgumentError, /block/)
    end

    it 'does not reach another thread' do
      Servus.with_context(actor: 'User#1') do
        expect(Thread.new { Servus.context.actor }.value).to be_nil
      end
    end
  end

  describe 'service calls' do
    it 'run with a call id and a new correlation id' do
      probe('Probe').call

      expect(contexts.sole).to have_attributes(call_id: a_string_matching(uuid),
                                               correlation_id: a_string_matching(uuid))
      expect(contexts.sole.call_id).not_to eq(contexts.sole.correlation_id)
    end

    it 'leave the context as it was once they return' do
      probe('Probe').call

      expect(Servus.context).to have_attributes(call_id: nil, correlation_id: nil)
    end

    it 'leave the context as it was when they raise' do
      stub_const('Raising', Class.new(Servus::Base) { def call = raise('boom') })

      expect { Raising.call }.to raise_error('boom')
      expect(Servus.context.call_id).to be_nil
    end

    it 'start a new correlation for each call made outside one' do
      service = probe('Probe')
      service.call
      service.call

      expect(contexts.map(&:correlation_id).uniq.size).to eq(2)
      expect(contexts.map(&:call_id).uniq.size).to eq(2)
    end

    it 'share the correlation with the calls they make, each with its own call id' do
      inner = probe('Inner')
      probe('Outer', inner:).call

      outer_context, inner_context = contexts
      expect(inner_context.correlation_id).to eq(outer_context.correlation_id)
      expect(inner_context.call_id).not_to eq(outer_context.call_id)
    end

    it 'see the actor and attributes from with_context' do
      inner = probe('Inner')
      Servus.with_context(actor: 'User#1', tenant: 'acme') { probe('Outer', inner:).call }

      expect(contexts).to all(have_attributes(actor: 'User#1', attributes: { tenant: 'acme' }))
    end

    it 'keep a correlation that is already set' do
      described_class.with(correlation_id: 'corr-1') { probe('Probe').call }

      expect(contexts.sole.correlation_id).to eq('corr-1')
    end
  end

  describe '#to_job' do
    it 'names the running call as the cause' do
      context = described_class.new(correlation_id: 'c', causation_id: 'earlier', call_id: 'now',
                                    actor: 'User#1', attributes: { tenant: 'acme' })

      expect(context.to_job).to eq('correlation_id' => 'c', 'causation_id' => 'now',
                                   'actor' => 'User#1', 'attributes' => { 'tenant' => 'acme' })
    end

    it 'keeps the causation when no call is running' do
      expect(described_class.new(causation_id: 'event-1').to_job['causation_id']).to eq('event-1')
    end
  end

  describe '.restore' do
    it 'runs the block in the context a job carried, with no call id' do
      data = { 'correlation_id' => 'c', 'causation_id' => 'cause', 'actor' => 'User#1',
               'attributes' => { 'tenant' => 'acme' } }

      described_class.with(call_id: 'stale') do
        described_class.restore(data) do
          expect(Servus.context).to have_attributes(correlation_id: 'c', causation_id: 'cause', call_id: nil,
                                                    actor: 'User#1', attributes: { tenant: 'acme' })
        end
      end
    end

    it 'runs the block in the current context when there is nothing to restore' do
      Servus.with_context(actor: 'User#1') do
        described_class.restore(nil) { expect(Servus.context.actor).to eq('User#1') }
      end
    end
  end
end
