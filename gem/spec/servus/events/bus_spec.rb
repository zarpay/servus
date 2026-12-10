# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Events::Bus, :inline_jobs do
  after do
    described_class.clear
    Servus.config.routers = nil
    ServiceA.reset!
    ServiceB.reset!
  end

  describe '.register_event' do
    it 'registers an event class for an event name' do
      event_class = Class.new(Servus::Event) do
        event_name :test_event
      end

      expect(described_class.event_for(:test_event)).to eq(event_class)
    end

    it 'raises if a second class registers for the same event name' do
      Class.new(Servus::Event) do
        event_name :duplicate_event
      end

      expect do
        Class.new(Servus::Event) do
          event_name :duplicate_event
        end
      end.to raise_error(RuntimeError, /already registered/)
    end
  end

  describe '.emit' do
    it 'is private: an event is emitted through its Event class or emits' do
      expect { described_class.emit(:test_event, {}) }.to raise_error(NoMethodError, /private method/)
    end

    it 'delegates to configured routers and executes invocations' do
      Class.new(Servus::Event) do
        event_name :test_event

        enqueue ServiceA do |payload|
          { user_id: payload[:user_id] }
        end
      end

      described_class.send(:emit, :test_event, { user_id: 42 })

      expect(ServiceA.calls).to eq([{ user_id: 42 }])
    end

    it 'deduplicates invocations by key — first wins' do
      invocation = Servus::Events::Invocation.new(
        service: ServiceA,
        params: { user_id: 1 },
        options: {}
      )

      router_a = Class.new(Servus::Events::Router) do
        define_method(:resolve) { |_name, _payload| [invocation] }
      end

      router_b = Class.new(Servus::Events::Router) do
        define_method(:resolve) { |_name, _payload| [invocation] }
      end

      Servus.config.routers = [router_a.new, router_b.new]

      described_class.send(:emit, :test_event, { user_id: 1 })

      expect(ServiceA.calls.length).to eq(1)
    end

    it 'processes routers in config array order' do
      inv_a = Servus::Events::Invocation.new(service: ServiceA, params: { id: 1 }, options: {})
      inv_b = Servus::Events::Invocation.new(service: ServiceB, params: { id: 2 }, options: {})

      router_a = Class.new(Servus::Events::Router) do
        define_method(:resolve) { |_name, _payload| [inv_a] }
      end

      router_b = Class.new(Servus::Events::Router) do
        define_method(:resolve) { |_name, _payload| [inv_b] }
      end

      Servus.config.routers = [router_a.new, router_b.new]

      described_class.send(:emit, :test_event, {})

      expect(ServiceA.calls).to eq([{ id: 1 }])
      expect(ServiceB.calls).to eq([{ id: 2 }])
    end
  end

  describe 'payload checks' do
    let(:emit) { ->(payload) { described_class.send(:emit, :checked_event, payload) } }

    it 'accepts strings, numbers, booleans, nil, symbols, and arrays and hashes of them' do
      payload = { 'name' => 'Ada', count: 1, ratio: 0.5, ok: true, gone: false, none: nil, kind: :admin,
                  tags: ['a', :b, 3], nested: { list: [{ deep: 'yes' }] } }

      expect { emit.call(payload) }.not_to raise_error
    end

    it 'rejects an object, naming where it sits' do
      expect { emit.call({ user: { record: Object.new } }) }
        .to raise_error(Servus::Events::Errors::InvalidPayloadError,
                        %r{:checked_event payload .*/user/record is Object})
    end

    it 'rejects an object inside an array, naming its index' do
      expect { emit.call({ items: [1, Time.now] }) }
        .to raise_error(Servus::Events::Errors::InvalidPayloadError, %r{/items/1 is Time})
    end

    it 'rejects a Hash key that is neither a String nor a Symbol' do
      expect { emit.call({ 1 => 'one' }) }
        .to raise_error(Servus::Events::Errors::InvalidPayloadError, %r{/1 is Integer})
    end

    it 'rejects a payload that is itself an object' do
      expect { emit.call(Object.new) }
        .to raise_error(Servus::Events::Errors::InvalidPayloadError, %r{ / is Object})
    end

    it 'dispatches nothing for a rejected payload' do
      received = []
      subscription = described_class.subscribe_all { |name, *| received << name }

      expect { emit.call({ at: Time.now }) }.to raise_error(Servus::Events::Errors::InvalidPayloadError)
      expect(received).to be_empty
    ensure
      ActiveSupport::Notifications.unsubscribe(subscription)
    end

    it 'unwraps a DataObject payload into its Hash' do
      received = nil
      subscription = described_class.subscribe_all { |_name, payload, _metadata| received = payload }

      emit.call(Servus::Support::DataObject.new({ user_id: 5 }))

      expect(received).to eq({ user_id: 5 })
      expect(received).to be_an_instance_of(Hash)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscription)
    end
  end

  describe 'notifications' do
    it 'publishes servus.events.<name> and emit.servus with the payload and the metadata' do
      events = []
      callback = ->(event) { events << event }

      ActiveSupport::Notifications.subscribed(callback, /\Aservus\.events\.|\Aemit\.servus\z/) do
        described_class.send(:emit, :noted_event, { id: 1 })
      end

      expect(events.map(&:name)).to eq(%w[servus.events.noted_event emit.servus])
      expect(events.map { |event| event.payload.keys }).to all(eq(%i[payload metadata]))
      expect(events.first.payload[:payload]).to eq({ id: 1 })
      expect(events.first.payload[:metadata]).to have_attributes(name: :noted_event)
      expect(events.first.payload[:metadata]).to be(events.last.payload[:metadata])
    end
  end

  describe '.subscribe_all' do
    it 'yields event_name and payload as positional args' do
      received = []

      described_class.subscribe_all do |event_name, payload, **|
        received << { event_name: event_name, payload: payload }
      end

      described_class.send(:emit, :gold_transferred, { amount: 50 })
      described_class.send(:emit, :user_created, { user_id: 1 })

      expect(received.length).to eq(2)
      expect(received[0]).to eq(event_name: :gold_transferred, payload: { amount: 50 })
      expect(received[1]).to eq(event_name: :user_created, payload: { user_id: 1 })
    end

    it 'yields the event metadata as the third argument' do
      received = nil
      subscription = described_class.subscribe_all { |*args| received = args }

      described_class.send(:emit, :test_event, { foo: 'bar' })

      event_name, payload, metadata = received
      expect(event_name).to eq(:test_event)
      expect(payload).to eq({ foo: 'bar' })
      expect(metadata).to be_a(Servus::Events::Metadata)
      expect(metadata).to have_attributes(name: :test_event, id: a_string_matching(/\A[0-9a-f-]{36}\z/))
    ensure
      ActiveSupport::Notifications.unsubscribe(subscription)
    end

    context 'when a subscriber raises' do
      let!(:subscription) { described_class.subscribe_all { |*| raise ArgumentError, 'subscriber broke' } }

      after { ActiveSupport::Notifications.unsubscribe(subscription) }

      it 'does not reach the code that emitted the event' do
        expect { described_class.send(:emit, :test_event, {}) }.not_to raise_error
      end

      it 'reports the error as handled through the ActiveSupport error reporter' do
        allow(ActiveSupport.error_reporter).to receive(:report)

        described_class.send(:emit, :test_event, {})

        expect(ActiveSupport.error_reporter).to have_received(:report)
          .with(an_instance_of(ArgumentError).and(having_attributes(message: 'subscriber broke')),
                handled: true, source: 'servus.events')
      end

      it 'logs the error, so it is seen even when no error tracker is subscribed' do
        logger = instance_double(Logger, error: nil, info: nil)
        allow(Servus::Support::Logger).to receive(:logger).and_return(logger)

        described_class.send(:emit, :test_event, {})

        expect(logger).to have_received(:error).with('Servus event subscriber raised ArgumentError: subscriber broke')
      end

      it 'still runs the other subscribers' do
        received = []
        other = described_class.subscribe_all { |event_name, *| received << event_name }

        described_class.send(:emit, :test_event, {})

        expect(received).to eq([:test_event])
      ensure
        ActiveSupport::Notifications.unsubscribe(other)
      end
    end

    it 'returns the subscription for manual unsubscribe' do
      received = false
      subscription = described_class.subscribe_all { |_event_name, _payload, **| received = true }

      described_class.send(:emit, :test_event, {})
      expect(received).to be true

      ActiveSupport::Notifications.unsubscribe(subscription)
    end
  end
end
