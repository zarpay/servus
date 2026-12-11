# frozen_string_literal: true

require 'spec_helper'
require 'active_support/core_ext/object/json'

RSpec.describe Servus::Base, '#decline ending the service' do
  after { Servus::Events::Bus.clear }

  let(:service_class) do
    Class.new(described_class) do
      schema arguments: {
        type: 'object',
        properties: {
          open: { type: 'boolean', default: false },
          steps: { type: 'array', default: [] }
        }
      }

      def call
        account_open!
        steps << :withdrew
        complete({ withdrawn: true })
      end

      private

      def account_open!
        return if open

        decline(:account_frozen, message: 'Account is closed', data: { reason: 'closed' })
      end
    end
  end

  it 'ends the service from a method called by call, skipping the rest of call' do
    steps = []
    service_class.call(steps:)

    expect(steps).to be_empty
  end

  it 'answers a declined response' do
    expect(service_class.call).not_to be_completed
  end

  it "answers the reason's code, kind, message and data" do
    expect(service_class.call).to be_declined(:account_frozen, kind: :conflict)
      .with_message('Account is closed')
      .with_data(reason: 'closed')
  end

  it 'leaves a passing check to continue' do
    expect(service_class.call(open: true)).to be_completed
  end

  it "uses the code's catalog message" do
    klass = Class.new(described_class) do
      def call = decline(:'treasury.account_not_found')
    end

    expect(klass.call.reason.message).to eq('Account not found')
  end

  it 'is logged as a declined result' do
    logger               = instance_spy(Logger)
    service_class.logger = logger

    service_class.call

    expect(logger).to have_received(:warn).with(/declined in [\d.]+ms with reason: account_frozen: Account is closed/)
  end

  it 'emits the events declared on decline' do
    klass = Class.new(described_class) do
      emits :account_refused, on: :decline

      def call = decline(:'records.invalid', message: 'refused')
    end
    allow(Servus::Events::Bus).to receive(:emit)

    klass.call

    expect(Servus::Events::Bus).to have_received(:emit)
      .with(:account_refused, have_attributes(code: :'records.invalid', message: 'refused'), service: klass)
  end

  it 'validates the reason against the decline schema' do
    klass = Class.new(described_class) do
      schema decline: { type: 'object', properties: { data: { properties: { reason: { type: 'string' } } } } }

      def call = decline(:'records.invalid', message: 'refused', data: { reason: 123 })
    end

    expect { klass.call }.to raise_error(Servus::ValidationError, /Invalid decline records.invalid/)
  end

  it "validates its data against the code's catalog schema" do
    klass = Class.new(described_class) do
      def call = decline(:'treasury.insufficient_funds', data: { available: 'ten' })
    end

    expect { klass.call }
      .to raise_error(Servus::InvalidResultError, /Invalid data for decline treasury.insufficient_funds/)
  end

  it 'reports missing data as invalid before the message that needs it is read' do
    klass = Class.new(described_class) do
      def call = decline(:'treasury.insufficient_funds', data: {})
    end

    expect { klass.call }
      .to raise_error(Servus::InvalidResultError, /Invalid data for decline treasury.insufficient_funds/)
  end

  context 'when call has rescue and ensure clauses' do
    let(:ran) { [] }
    let(:klass) do
      ran = self.ran
      Class.new(described_class) do
        define_method(:call) do
          decline(:'records.invalid', message: 'refused')
        rescue StandardError
          complete({ rescued: true })
        ensure
          ran << :ensure
        end
      end
    end

    it 'is not rescued as an exception' do
      expect(klass.call).not_to be_completed
    end

    it 'runs ensure' do
      klass.call

      expect(ran).to eq([:ensure])
    end
  end

  it 'ends only the service that called it' do
    inner = Class.new(described_class) do
      def call = decline(:'records.invalid', message: 'inner refused')
    end
    outer = Class.new(described_class) do
      define_method(:call) do
        result = inner.call
        complete({ inner_declined: !result.completed? })
      end
    end

    expect(outer.call).to be_completed.and(have_attributes(data: have_attributes(inner_declined: true)))
  end

  it 'passes through rescue_from untouched' do
    klass = Class.new(described_class) do
      rescue_from ArgumentError, use: :'ledger.unbalanced'

      def call = decline(:'records.invalid', message: 'refused')
    end

    expect(klass.call.reason.message).to eq('refused')
  end
end
