# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Context do
  # A service that records the context it runs in, and optionally calls another.
  def probe(name, inner: nil)
    seen = contexts
    stub_const(
      name,
      Class.new(Servus::Base) do
        define_method(:call) do
          seen << Servus.context
          inner&.call
          complete({})
        end
      end
    )
  end

  let(:contexts) { [] }
  let(:uuid) { /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/ }

  describe 'outside any call or with_context' do
    it 'is empty' do
      expect(Servus.context).to have_attributes(
        correlation_id: nil,
        causation_id: nil,
        actor: nil,
        attributes: {}
      )
    end

    it 'is what Servus::Context.current returns' do
      expect(Servus.context).to be(described_class.current)
    end

    it 'is frozen' do
      expect(Servus.context).to be_frozen
    end

    it 'has frozen attributes' do
      expect(Servus.context.attributes).to be_frozen
    end
  end

  describe 'Servus.with_context' do
    it 'sets the actor and attributes inside the block' do
      inside = Servus.with_context(actor: 'User#1', tenant: 'acme') { Servus.context }

      expect(inside).to have_attributes(actor: 'User#1', attributes: { tenant: 'acme' })
    end

    it 'returns what the block returns' do
      expect(Servus.with_context(actor: 'a') { :done }).to eq(:done)
    end

    it 'restores the surrounding context afterwards' do
      Servus.with_context(actor: 'a', tenant: 'acme') { :done }

      expect(Servus.context).to have_attributes(actor: nil, attributes: {})
    end

    context 'when the block raises' do
      def raise_within_context
        Servus.with_context(actor: 'a', tenant: 'acme') { raise 'boom' }
      end

      it 'lets the error through' do
        expect { raise_within_context }.to raise_error('boom')
      end

      # The context once the error has left the block.
      def context_after_raise
        raise_within_context
      rescue RuntimeError
        Servus.context
      end

      it 'restores the surrounding context' do
        expect(context_after_raise).to have_attributes(actor: nil, attributes: {})
      end
    end

    context 'when nested' do
      # The attributes inside a nested block, and back in the outer block after it.
      let(:attributes) do
        Servus.with_context(tenant: 'acme', region: 'eu') do
          {
            inner: Servus.with_context(region: 'us', request_id: 'r1') { Servus.context.attributes },
            outer: Servus.context.attributes
          }
        end
      end

      # The actor inside a block nested in one acting as User#1.
      def actor_within(**changes)
        Servus.with_context(actor: 'User#1') do
          Servus.with_context(**changes) { Servus.context.actor }
        end
      end

      it 'merges attributes with the surrounding ones' do
        expect(attributes[:inner]).to eq({ tenant: 'acme', region: 'us', request_id: 'r1' })
      end

      it 'restores the surrounding attributes after the nested block' do
        expect(attributes[:outer]).to eq({ tenant: 'acme', region: 'eu' })
      end

      it 'replaces the actor when given one' do
        expect(actor_within(actor: 'User#2')).to eq('User#2')
      end

      it 'keeps the surrounding actor when not given one' do
        expect(actor_within(tenant: 'acme')).to eq('User#1')
      end

      it 'clears the actor when given nil' do
        expect(actor_within(actor: nil)).to be_nil
      end
    end

    it 'starts a correlation for its block' do
      expect(Servus.with_context(actor: 'a') { Servus.context.correlation_id }).to match(uuid)
    end

    it 'ends the correlation with its block' do
      Servus.with_context(actor: 'a') { :done }

      expect(Servus.context.correlation_id).to be_nil
    end

    context 'when given a correlation_id' do
      let(:inside) { Servus.with_context(correlation_id: 'req-1') { Servus.context } }

      it 'uses it as given' do
        expect(inside.correlation_id).to eq('req-1')
      end

      it 'does not store it as an attribute' do
        expect(inside.attributes).not_to have_key(:correlation_id)
      end
    end

    it 'keeps the surrounding correlation when nested' do
      correlation_id = Servus.with_context(correlation_id: 'req-1') do
        Servus.with_context(actor: 'User#2', tenant: 'acme') { Servus.context.correlation_id }
      end

      expect(correlation_id).to eq('req-1')
    end

    context 'with several services called in one block' do
      before do
        service = probe('Probe')
        Servus.with_context(actor: 'User#1') do
          service.call
          service.call
        end
      end

      it 'gives every service the same correlation' do
        expect(contexts.map(&:correlation_id).uniq.size).to eq(1)
      end

      it 'gives every service its own cause' do
        expect(contexts.map(&:causation_id).uniq.size).to eq(2)
      end
    end

    it 'gives calls in a block with correlation_id: that id' do
      Servus.with_context(correlation_id: 'req-1') { probe('Probe').call }

      expect(contexts.sole.correlation_id).to eq('req-1')
    end

    it 'does not reach another thread' do
      actor = Servus.with_context(actor: 'User#1') { Thread.new { Servus.context.actor }.value }

      expect(actor).to be_nil
    end
  end

  describe 'service calls' do
    context 'when called outside any context' do
      before { probe('Probe').call }

      it 'run with a new causation id and correlation id' do
        expect(contexts.sole).to have_attributes(
          causation_id: a_string_matching(uuid),
          correlation_id: a_string_matching(uuid)
        )
      end

      it 'run as their own cause, apart from the correlation' do
        expect(contexts.sole.causation_id).not_to eq(contexts.sole.correlation_id)
      end
    end

    it 'leave the context as it was once they return' do
      probe('Probe').call

      expect(Servus.context).to have_attributes(causation_id: nil, correlation_id: nil)
    end

    context 'when they raise' do
      before { stub_const('Raising', Class.new(Servus::Base) { def call = raise('boom') }) }

      it 'let the error through' do
        expect { Raising.call }.to raise_error('boom')
      end

      # The context once the error has left the call.
      def context_after_raise
        Raising.call
      rescue RuntimeError
        Servus.context
      end

      it 'leave the context as it was' do
        expect(context_after_raise.causation_id).to be_nil
      end
    end

    context 'when called twice outside a correlation' do
      before do
        service = probe('Probe')
        service.call
        service.call
      end

      it 'start a new correlation for each call' do
        expect(contexts.map(&:correlation_id).uniq.size).to eq(2)
      end

      it 'give each call its own cause' do
        expect(contexts.map(&:causation_id).uniq.size).to eq(2)
      end
    end

    context 'when they call another service' do
      before { probe('Outer', inner: probe('Inner')).call }

      it 'share the correlation with the calls they make' do
        expect(contexts.last.correlation_id).to eq(contexts.first.correlation_id)
      end

      it 'give the calls they make their own cause' do
        expect(contexts.last.causation_id).not_to eq(contexts.first.causation_id)
      end
    end

    it 'see the actor and attributes from with_context' do
      inner = probe('Inner')
      Servus.with_context(actor: 'User#1', tenant: 'acme') { probe('Outer', inner:).call }

      expect(contexts).to all(have_attributes(actor: 'User#1', attributes: { tenant: 'acme' }))
    end

    it 'keep a correlation that is already set' do
      described_class.within(correlation_id: 'corr-1') { probe('Probe').call }

      expect(contexts.sole.correlation_id).to eq('corr-1')
    end
  end

  describe '#to_job' do
    it 'carries the chain, with what is running now as the cause' do
      context = described_class.new(
        correlation_id: 'c',
        causation_id: 'now',
        actor: 'User#1',
        attributes: { tenant: 'acme' },
        given: [:tenant]
      )

      expect(context.to_job).to eq(
        'correlation_id' => 'c',
        'causation_id' => 'now',
        'actor' => 'User#1',
        'attributes' => { 'tenant' => 'acme' },
        'given' => ['tenant']
      )
    end
  end

  describe '.restore' do
    it 'runs the block in the context a job carried' do
      data = {
        'correlation_id' => 'c',
        'causation_id' => 'cause',
        'actor' => 'User#1',
        'attributes' => { 'tenant' => 'acme' }
      }

      restored = described_class.within(causation_id: 'stale') do
        described_class.restore(data) { Servus.context }
      end

      expect(restored).to have_attributes(
        correlation_id: 'c',
        causation_id: 'cause',
        actor: 'User#1',
        attributes: { tenant: 'acme' }
      )
    end

    it 'runs the block in the current context when there is nothing to restore' do
      actor = Servus.with_context(actor: 'User#1') do
        described_class.restore(nil) { Servus.context.actor }
      end

      expect(actor).to eq('User#1')
    end
  end
end
