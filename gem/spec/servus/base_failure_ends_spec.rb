# frozen_string_literal: true

require 'spec_helper'
require 'active_support/core_ext/object/json'

RSpec.describe Servus::Base, '#failure ending the service' do
  after { Servus::Events::Bus.clear }

  let(:service_class) do
    Class.new(described_class) do
      def initialize(open: false, steps: [])
        @open  = open
        @steps = steps
      end

      def call
        account_open!
        @steps << :withdrew
        success({ withdrawn: true })
      end

      private

      def account_open!
        return if @open

        failure(:account_frozen, message: 'Account is closed', data: { reason: 'closed' })
      end
    end
  end

  it 'ends the service from a method called by call' do
    steps  = []
    result = service_class.call(steps:)

    expect(steps).to be_empty
    expect(result).not_to be_success
  end

  it 'answers a failed response' do
    result = service_class.call

    expect(result).to be_service_failure(:account_frozen).with_message('Account is closed')
    expect(result.error.kind).to eq(:conflict)
    expect(result.error.data.reason).to eq('closed')
  end

  it 'leaves a passing check to continue' do
    expect(service_class.call(open: true)).to be_success
  end

  it "uses the code's catalog message" do
    klass = Class.new(described_class) do
      def call = failure(:'treasury.account_not_found')
    end

    expect(klass.call.error.message).to eq('Account not found')
  end

  it 'is logged as a failed result' do
    logger               = instance_spy(Logger)
    service_class.logger = logger

    service_class.call

    expect(logger).to have_received(:warn).with(/failed in [\d.]+ms with error: account_frozen: Account is closed/)
  end

  it 'emits the events declared on failure' do
    klass = Class.new(described_class) do
      emits :account_refused, on: :failure

      def call = failure(:'records.invalid', message: 'refused')
    end
    allow(Servus::Events::Bus).to receive(:emit)

    klass.call

    expect(Servus::Events::Bus).to have_received(:emit)
      .with(:account_refused, have_attributes(code: :'records.invalid', message: 'refused'), service: klass)
  end

  it 'validates the error against the failure schema' do
    klass = Class.new(described_class) do
      schema failure: { type: 'object', properties: { data: { properties: { reason: { type: 'string' } } } } }

      def call = failure(:'records.invalid', message: 'refused', data: { reason: 123 })
    end

    expect { klass.call }.to raise_error(Servus::ValidationError, /Invalid failure records.invalid/)
  end

  it "validates its data against the code's catalog schema" do
    klass = Class.new(described_class) do
      def call = failure(:'treasury.insufficient_funds', data: { available: 'ten' })
    end

    expect { klass.call }
      .to raise_error(Servus::InvalidResultError, /Invalid data for error treasury.insufficient_funds/)
  end

  it 'reports missing data as invalid before the message that needs it is read' do
    klass = Class.new(described_class) do
      def call = failure(:'treasury.insufficient_funds', data: {})
    end

    expect { klass.call }
      .to raise_error(Servus::InvalidResultError, /Invalid data for error treasury.insufficient_funds/)
  end

  it 'is not rescued as an exception, and runs ensure' do
    ran   = []
    klass = Class.new(described_class) do
      define_method(:call) do
        failure(:'records.invalid', message: 'refused')
      rescue StandardError
        success({ rescued: true })
      ensure
        ran << :ensure
      end
    end

    expect(klass.call).not_to be_success
    expect(ran).to eq([:ensure])
  end

  it 'ends only the service that called it' do
    inner = Class.new(described_class) do
      def call = failure(:'records.invalid', message: 'inner refused')
    end
    outer = Class.new(described_class) do
      define_method(:call) do
        result = inner.call
        success({ inner_failed: !result.success? })
      end
    end

    result = outer.call

    expect(result).to be_success
    expect(result.data.inner_failed).to be true
  end

  it 'passes through rescue_from untouched' do
    klass = Class.new(described_class) do
      rescue_from ArgumentError, use: :'ledger.unbalanced'

      def call = failure(:'records.invalid', message: 'refused')
    end

    expect(klass.call.error.message).to eq('refused')
  end
end
