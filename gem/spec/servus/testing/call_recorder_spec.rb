# frozen_string_literal: true

require 'spec_helper'
require 'servus/extensions/async'

RSpec.describe Servus::Testing::CallRecorder do
  let(:service_class) do
    stub_const(
      'Recorded::Service',
      Class.new(Servus::Base) do
        schema arguments: {
          type: 'object',
          properties: { amount: { type: 'integer' } }
        }

        def call
          complete({ amount: amount })
        end
      end
    )
  end

  before do
    Servus::Extensions::Async.install!
  end

  describe '.record' do
    context 'with a synchronous call' do
      it 'returns the arguments of each call' do
        calls = described_class.record(service_class, async: false) do
          service_class.call(amount: 5)
          service_class.call(amount: 6)
        end

        expect(calls).to eq([{ amount: 5 }, { amount: 6 }])
      end

      it 'runs the service, so the caller gets its real response' do
        response = nil

        described_class.record(service_class, async: false) do
          response = service_class.call(amount: 5)
        end

        expect(response.data).to eq({ amount: 5 })
      end
    end

    context 'with an async call' do
      it 'returns the arguments of each call' do
        calls = described_class.record(service_class, async: true) do
          service_class.call_async(amount: 7)
        end

        expect(calls).to eq([{ amount: 7 }])
      end

      it 'enqueues no job' do
        described_class.record(service_class, async: true) do
          service_class.call_async(amount: 7)
        end

        expect(ActiveJob::Base.queue_adapter.enqueued_jobs).to be_empty
      end

      it 'records a call made through set' do
        calls = described_class.record(service_class, async: true) do
          service_class.set(queue: :ravens).call_async(amount: 8)
        end

        expect(calls).to eq([{ amount: 8 }])
      end
    end

    it 'puts the class method back afterwards' do
      described_class.record(service_class, async: false) { nil }

      expect(service_class.singleton_class.instance_methods(false)).not_to include(:call)
    end

    it 'puts the class method back when the block raises' do
      begin
        described_class.record(service_class, async: false) { raise 'boom' }
      rescue RuntimeError
        nil
      end

      expect(service_class.singleton_class.instance_methods(false)).not_to include(:call)
    end

    it "puts back the class's own definition of the method" do
      service_class.singleton_class.define_method(:call) { |**| :own }

      described_class.record(service_class, async: false) { nil }

      expect(service_class.call).to eq(:own)
    end
  end
end
