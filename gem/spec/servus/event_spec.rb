# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Event, :inline_jobs do
  # Event invocation enqueues through ActiveJob, which resolves a job by its
  # class name — so an anonymous service has nothing to serialise. Give each
  # fixture a real constant.
  def named_service(name = 'DummyService', &body)
    stub_const(name, Class.new(Servus::Base, &body))
  end

  # Start and end with an empty Bus, so a fixture event registered at load
  # never clashes with one an example defines, in any order.
  before { Servus::Events::Bus.clear }

  after do
    Servus::Events::Bus.clear
  end

  describe '.event_name' do
    context 'when declared' do
      let!(:event_class) do
        Class.new(described_class) do
          event_name :account_created
        end
      end

      it 'declares the event name' do
        expect(event_class.event_name).to eq(:account_created)
      end

      it 'subscribes the event to the Bus' do
        expect(Servus::Events::Bus.event_for(:account_created)).to eq(event_class)
      end
    end

    it 'raises if called twice' do
      expect do
        Class.new(described_class) do
          event_name :first
          event_name :second
        end
      end.to raise_error(RuntimeError, /already subscribed/)
    end

    it 'infers the name from a named class' do
      stub_const('OrderPlaced', Class.new(described_class))
      OrderPlaced.ensure_registered!

      expect(OrderPlaced.event_name).to eq(:order_placed)
    end

    it 'strips module namespacing via demodulize' do
      stub_const('Events::OrderPlaced', Class.new(described_class))
      Events::OrderPlaced.ensure_registered!

      expect(Events::OrderPlaced.event_name).to eq(:order_placed)
    end

    it 'does not override an explicit event name' do
      event_class = Class.new(described_class) do
        event_name :custom_name
      end
      event_class.ensure_registered!

      expect(event_class.event_name).to eq(:custom_name)
    end

    it 'returns nil for anonymous classes' do
      event_class = Class.new(described_class)
      event_class.ensure_registered!

      expect(event_class.event_name).to be_nil
    end
  end

  describe '.invoke' do
    it 'declares a service invocation with payload mapping' do
      dummy_service = named_service

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service do |payload|
          { user_id: payload[:user_id] }
        end
      end

      expect(event_class.invocations).to contain_exactly(
        include(service_class: dummy_service, mapper: a_kind_of(Proc))
      )
    end

    it 'passes the full payload when no block is given' do
      dummy_service = named_service do
        class << self
          def call(**args)
            @called_with = args
            Servus::Response.new(data: args)
          end
        end

        class << self
          attr_reader :called_with
        end
      end

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service
      end

      event_class.handle({ user_id: 123, email: 'test@example.com' })

      expect(dummy_service.called_with).to eq({ user_id: 123, email: 'test@example.com' })
    end

    it 'refuses an option it does not know, when the class is declared' do
      dummy_service = named_service

      expect do
        Class.new(described_class) do
          enqueue dummy_service, async: true
        end
      end.to raise_error(ArgumentError, /unknown enqueue option :async/)
    end

    it 'supports conditional execution with :if option' do
      dummy_service = named_service

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service, if: ->(payload) { payload[:premium] } do |payload|
          { user_id: payload[:user_id] }
        end
      end

      invocations = event_class.invocations
      expect(invocations.first[:options][:if]).to be_a(Proc)
    end
  end

  describe '.handle' do
    it 'dispatches to the configured service' do
      dummy_service = named_service do
        class << self
          def call(**args)
            @called_with = args
            Servus::Response.new(data: { result: 'done' })
          end
        end

        class << self
          attr_reader :called_with
        end
      end

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service do |payload|
          { user_id: payload[:user_id] }
        end
      end

      event_class.handle({ user_id: 123, email: 'test@example.com' })

      expect(dummy_service.called_with).to eq({ user_id: 123 })
    end

    it 'respects :if condition - invokes when true' do
      dummy_service = named_service do
        class << self
          def call(**_args)
            @call_count = 1
            Servus::Response.new(data: nil)
          end
        end

        class << self
          attr_reader :call_count
        end
      end

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service, if: ->(payload) { payload[:premium] } do |payload|
          { user_id: payload[:user_id] }
        end
      end

      event_class.handle({ user_id: 123, premium: true })

      expect(dummy_service.call_count).to eq(1)
    end

    it 'respects :if condition - skips when false' do
      dummy_service = named_service do
        class << self
          def call(**_args)
            @call_count = 1
            Servus::Response.new(data: nil)
          end
        end

        class << self
          attr_reader :call_count
        end
      end

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service, if: ->(payload) { payload[:premium] } do |payload|
          { user_id: payload[:user_id] }
        end
      end

      event_class.handle({ user_id: 123, premium: false })

      expect(dummy_service.call_count).to be_nil
    end

    it 'respects :unless condition - invokes when false' do
      dummy_service = named_service do
        class << self
          def call(**_args)
            @call_count = 1
            Servus::Response.new(data: nil)
          end
        end

        class << self
          attr_reader :call_count
        end
      end

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service, unless: ->(payload) { payload[:spam] } do |payload|
          { user_id: payload[:user_id] }
        end
      end

      event_class.handle({ user_id: 123, spam: false })

      expect(dummy_service.call_count).to eq(1)
    end

    it 'respects :unless condition - skips when true' do
      dummy_service = named_service do
        class << self
          def call(**_args)
            @call_count = 1
            Servus::Response.new(data: nil)
          end
        end

        class << self
          attr_reader :call_count
        end
      end

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service, unless: ->(payload) { payload[:spam] } do |payload|
          { user_id: payload[:user_id] }
        end
      end

      event_class.handle({ user_id: 123, spam: true })

      expect(dummy_service.call_count).to be_nil
    end

    it 'invokes multiple services in order' do
      calls = []

      service1 = named_service('ServiceOne') do
        define_singleton_method(:call) do |**args|
          calls << [:service1, args]
          Servus::Response.new(data: nil)
        end
      end

      service2 = named_service('ServiceTwo') do
        define_singleton_method(:call) do |**args|
          calls << [:service2, args]
          Servus::Response.new(data: nil)
        end
      end

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue service1 do |payload|
          { id: payload[:user_id] }
        end

        enqueue service2 do |payload|
          { user: payload[:user_id] }
        end
      end

      event_class.handle({ user_id: 123 })

      expect(calls).to eq(
        [
          [:service1, { id: 123 }],
          [:service2, { user: 123 }]
        ]
      )
    end

    it 'enqueues the service' do
      dummy_service = named_service do
        class << self
          def set(**options)
            @scheduled_with = options
            self
          end

          def call_async(**args)
            @async_called_with = args
          end
        end

        class << self
          attr_reader :async_called_with, :scheduled_with
        end
      end

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service do |payload|
          { user_id: payload[:user_id] }
        end
      end

      event_class.handle({ user_id: 456 })

      expect(dummy_service.async_called_with).to eq({ user_id: 456 })
    end

    context 'with scheduling options' do
      # A service that records what it was scheduled with and called with.
      let(:dummy_service) do
        named_service do
          class << self
            def set(**options)
              @scheduled_with = options
              self
            end

            def call_async(**args)
              @async_called_with = args
            end
          end

          class << self
            attr_reader :async_called_with, :scheduled_with
          end
        end
      end

      # Handles a payload with an event that enqueues the service with +options+.
      def handle_enqueueing_with(options, payload)
        service = dummy_service

        Class.new(described_class) do
          event_name :user_created

          enqueue service, **options do |data|
            { user_id: data[:user_id] }
          end
        end.handle(payload)
      end

      context 'when given the queue option' do
        before { handle_enqueueing_with({ queue: :mailers }, { user_id: 789 }) }

        it 'enqueues the service with the mapped payload' do
          expect(dummy_service.async_called_with).to eq({ user_id: 789 })
        end

        it 'schedules the call with the queue option' do
          expect(dummy_service.scheduled_with).to eq({ queue: :mailers })
        end
      end

      context 'when given several options' do
        before { handle_enqueueing_with({ queue: :critical, wait: 10.minutes, priority: 5 }, { user_id: 123 }) }

        it 'enqueues the service with the mapped payload' do
          expect(dummy_service.async_called_with).to eq({ user_id: 123 })
        end

        it 'schedules the call with every option' do
          expect(dummy_service.scheduled_with).to eq({ queue: :critical, wait: 10.minutes, priority: 5 })
        end
      end
    end
  end

  describe '.invocations_for' do
    it 'returns Invocation objects for the given payload' do
      dummy_service = named_service

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service do |payload|
          { user_id: payload[:user_id] }
        end
      end

      expect(event_class.invocations_for({ user_id: 42 })).to contain_exactly(
        a_kind_of(Servus::Events::Invocation).and(have_attributes(service: dummy_service, params: { user_id: 42 }))
      )
    end

    context 'with an if condition' do
      let(:event_class) do
        dummy_service = named_service

        Class.new(described_class) do
          event_name :user_created

          enqueue dummy_service, if: ->(p) { p[:premium] } do |payload|
            { user_id: payload[:user_id] }
          end
        end
      end

      it 'filters out invocations that fail it' do
        expect(event_class.invocations_for({ user_id: 1, premium: false })).to be_empty
      end

      it 'keeps invocations that pass it' do
        expect(event_class.invocations_for({ user_id: 1, premium: true }).length).to eq(1)
      end
    end

    context 'with metadata' do
      let(:metadata) { Servus::Events::Metadata.build(:user_created) }

      let(:event_class) do
        dummy_service = named_service

        Class.new(described_class) do
          event_name :user_created

          enqueue dummy_service, if: ->(_payload, metadata) { metadata.actor == 'user-7' } do |payload, metadata|
            { user_id: payload[:user_id], by: metadata.actor }
          end

          enqueue dummy_service, unless: ->(payload) { payload[:quiet] } do |payload|
            { user_id: payload[:user_id] }
          end
        end
      end

      it 'gives it to a block and a condition that take a second argument' do
        invocations = event_class.invocations_for({ user_id: 1 }, metadata.with(actor: 'user-7'))

        expect(invocations.map(&:params)).to eq([{ user_id: 1, by: 'user-7' }, { user_id: 1 }])
      end

      it 'asks a condition that takes it, and one that takes the payload alone' do
        invocations = event_class.invocations_for({ user_id: 1, quiet: true }, metadata)

        expect(invocations).to be_empty
      end

      it "passes a completed call's data on when there is no block" do
        dummy_service = named_service
        event         = Class.new(described_class) { enqueue dummy_service }
        data          = Servus::Response.new(data: { user_id: 1 }).data

        expect(event.invocations_for(data, metadata).map(&:params)).to eq([{ user_id: 1 }])
      end

      it 'passes the whole payload on when there is no block' do
        dummy_service = named_service
        event         = Class.new(described_class) { enqueue dummy_service }

        expect(event.invocations_for({ user_id: 1 }, metadata).map(&:params)).to eq([{ user_id: 1 }])
      end
    end

    it 'passes scheduling options through to the Invocation' do
      dummy_service = named_service

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service, queue: :mailers do |payload|
          { user_id: payload[:user_id] }
        end
      end

      invocation = event_class.invocations_for({ user_id: 1 }).first
      expect(invocation.options[:queue]).to eq(:mailers)
    end

    it 'excludes if/unless from the Invocation options' do
      dummy_service = named_service

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue dummy_service, if: ->(_p) { true } do |payload|
          { user_id: payload[:user_id] }
        end
      end

      invocation = event_class.invocations_for({ user_id: 1 }).first
      expect(invocation.options.keys).not_to include(:if, :unless)
    end

    it 'raises a clear error for a Reason payload passed through without a block' do
      dummy_service = named_service
      reason        = Servus::Codes.build(:account_frozen)

      event_class = Class.new(described_class) do
        event_name :account_declined

        enqueue dummy_service
      end

      expect { event_class.invocations_for(reason) }
        .to raise_error(Servus::Events::Errors::InvalidArgumentsError, /are a Servus::Reason, not a Hash/)
    end

    it 'raises the same error for a block that does not return a Hash' do
      dummy_service = named_service

      event_class = Class.new(described_class) do
        event_name :user_created

        enqueue(dummy_service) { |payload| payload[:user_id] }
      end

      expect { event_class.invocations_for({ user_id: 1 }) }
        .to raise_error(Servus::Events::Errors::InvalidArgumentsError, /are a Integer, not a Hash/)
    end
  end

  describe '.emit' do
    it 'emits the event via the Bus' do
      event_class = Class.new(described_class) do
        event_name :emit_test_event
      end

      expect { event_class.emit({ user_id: 123 }) }
        .to emit_event(:emit_test_event)
        .with(hash_including(user_id: 123))
    end

    it 'raises if no event name configured' do
      event_class = Class.new(described_class)

      expect { event_class.emit({ data: 'test' }) }
        .to raise_error(RuntimeError, /No event configured/)
    end
  end

  describe '.schema' do
    it 'defines payload schema for validation' do
      event_class = Class.new(described_class) do
        event_name :user_created

        schema payload: {
          type: 'object',
          required: ['user_id'],
          properties: {
            user_id: { type: 'integer' }
          }
        }
      end

      expect(event_class.schema_for(:payload)).to include('type' => 'object', 'required' => ['user_id'])
    end

    it 'validates payload when emitting' do
      event_class = Class.new(described_class) do
        event_name :user_created

        schema payload: {
          type: 'object',
          required: ['user_id'],
          properties: {
            user_id: { type: 'integer' }
          }
        }
      end

      expect { event_class.emit({ user_id: 123 }) }.not_to raise_error
    end

    it 'raises ValidationError for invalid payload' do
      event_class = Class.new(described_class) do
        event_name :user_created

        schema payload: {
          type: 'object',
          required: ['user_id'],
          properties: {
            user_id: { type: 'integer' }
          }
        }
      end

      expect { event_class.emit({ user_id: 'not-an-integer' }) }
        .to raise_error(Servus::ValidationError, /user_id/)
    end
  end
end
