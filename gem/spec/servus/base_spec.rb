# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Base do
  # Example service for testing
  class TestServiceV2 < Servus::Base
    # data is whatever the completion should carry.
    schema arguments: {
      type: 'object',
      properties: {
        should_complete: { type: 'boolean', default: true },
        data: {}
      }
    }

    def call
      if should_complete
        complete(data)
      else
        decline(:'records.invalid', message: 'invalid record')
      end
    end

    def call_error
      error!(:'ledger.unbalanced', message: 'error message')
    end
  end

  describe '.call' do
    let(:custom_data) { { key: 'value' } }

    it 'instantiates the service and calls #call' do
      result = TestServiceV2.call(should_complete: true)
      expect(result).to be_completed
    end

    it 'builds the service from its arguments' do
      result = TestServiceV2.call(should_complete: true, data: custom_data)
      expect(result.data).to eq(custom_data)
    end

    it 'validates arguments using Validator' do
      expect(Servus::Schema::Validator).to receive(:validate_arguments!)
        .with(TestServiceV2, { should_complete: true, data: custom_data })
        .exactly(1).times

      TestServiceV2.call(should_complete: true, data: custom_data)
    end

    it 'returns an Servus::Response object' do
      result = TestServiceV2.call(should_complete: true, data: custom_data)
      expect(result).to be_a(Servus::Response)
    end

    it 'validates result using Validator' do
      expect(Servus::Schema::Validator).to receive(:validate_result!)
        .with(TestServiceV2, an_instance_of(Servus::Response))
        .exactly(1).times

      TestServiceV2.call(should_complete: true, data: custom_data)
    end

    context 'with a logger on the service' do
      let(:logger) { instance_spy(Logger) }

      before { TestServiceV2.logger = logger }
      after { TestServiceV2.logger = nil }

      it 'logs the call with its arguments' do
        TestServiceV2.call(should_complete: true, data: custom_data)

        expect(logger).to have_received(:info)
          .with("Calling TestServiceV2 with args: #{{ should_complete: true, data: custom_data }.inspect}").once
      end

      it 'logs a completion with its duration' do
        TestServiceV2.call(should_complete: true, data: custom_data)

        expect(logger).to have_received(:info).with(/\ATestServiceV2 completed in [\d.]+ms\z/).once
      end

      it 'logs a decline with its duration and reason' do
        TestServiceV2.call(should_complete: false)

        expect(logger).to have_received(:warn)
          .with(/\ATestServiceV2 declined in [\d.]+ms with reason: records.invalid: invalid record\z/).once
      end

      context 'when the call raises' do
        before do
          allow(Servus::Schema::Validator).to receive(:validate_arguments!).and_raise(StandardError, 'kaboom')
        end

        def call_service
          TestServiceV2.call(should_complete: true, data: custom_data)
        end

        it 'lets the uncaught exception propagate' do
          expect { call_service }.to raise_error(StandardError, 'kaboom')
        end

        it 'logs the uncaught exception' do
          begin
            call_service
          rescue StandardError
            nil
          end

          expect(logger).to have_received(:error)
            .with('TestServiceV2 uncaught exception: StandardError - kaboom').once
        end
      end
    end
  end

  describe '#complete' do
    let(:test_cases) { [nil, 'completion data', { key: 'value' }, %w[array data], 123, true] }

    it 'returns a completed Servus::Response' do
      result = TestServiceV2.call(should_complete: true, data: 'completion data')

      expect(result).to be_a(Servus::Response).and have_attributes(
        reason: nil,
        completed?: true,
        data: 'completion data'
      )
    end

    it 'can handle different types of data' do
      test_cases.each do |data|
        result = TestServiceV2.call(should_complete: true, data: data)
        expect(result.data).to eq(data)
      end
    end
  end

  describe '#decline' do
    let(:result) { TestServiceV2.call(should_complete: false) }

    it 'is a declined Servus::Response' do
      expect(result).to be_a(Servus::Response).and have_attributes(
        data: nil,
        completed?: false,
        reason: a_kind_of(Servus::Reason)
      )
    end

    it 'has a reason with a kind, a code and a message' do
      expect(result.reason.to_h)
        .to eq({ code: :'records.invalid', kind: :unprocessable, message: 'invalid record', data: nil })
    end

    # What +decline+ ends the service with.
    def decline_of(...)
      catch(:service_declined) { TestServiceV2.send(:new).send(:decline, ...) }
    end

    it "is private: it is for the service's own code" do
      expect { TestServiceV2.send(:new).decline(:account_frozen) }.to raise_error(NoMethodError, /private method/)
    end

    it 'ends the service: nothing after it runs' do
      service = Class.new(Servus::Base) do
        def call
          decline(:account_frozen)
          complete(reached: true)
        end
      end

      expect(service.call).to be_declined(:account_frozen)
    end

    it 'refuses a message given in place of a code' do
      expect { decline_of('Custom message') }
        .to raise_error(Servus::Codes::UnknownCodeError, /"Custom message" is not a code/)
    end

    it 'refuses a kind given in place of a code' do
      expect { decline_of(:not_found) }
        .to raise_error(Servus::Codes::UnknownCodeError, /It is a kind/)
    end

    it 'refuses a short code, and suggests the full one' do
      expect { decline_of(:insufficient_funds, data: { available: 1 }) }
        .to raise_error(Servus::Codes::UnknownCodeError, /Did you mean :"treasury.insufficient_funds"/)
    end

    it 'uses the kind in words when the entry has no message' do
      result = decline_of(:'ledger.unavailable')

      expect(result.reason).to have_attributes(kind: :unavailable, message: 'Unavailable')
    end

    it 'uses the catalog message of the code it names' do
      result = decline_of(:account_frozen)

      catalog_decline = be_declined(:account_frozen).with_message('Account is frozen')

      expect(result).to catalog_decline.and(have_attributes(reason: an_object_having_attributes(kind: :conflict)))
    end

    it 'prefers a message given at the call site' do
      result = decline_of(:account_frozen, message: 'Custom message')

      expect(result.reason).to have_attributes(code: :account_frozen, message: 'Custom message')
    end

    it 'carries data on the reason, not on the response' do
      data   = { reason: 'invalid', code: 42 }
      result = decline_of(:'records.invalid', message: 'Something was invalid', data: data)

      expect(result).to have_attributes(
        completed?: false,
        data: nil,
        reason: an_object_having_attributes(
          message: 'Something was invalid',
          data: { reason: 'invalid', code: 42 }
        )
      )
    end

    it 'defaults the reason data to nil' do
      expect(decline_of(:'records.invalid').reason.data).to be_nil
    end

    it 'works with data and a catalog code' do
      result = decline_of(:'treasury.account_not_found', data: { searched_id: 99 })

      expect(result.reason).to have_attributes(
        kind: :not_found,
        message: 'Account not found',
        data: { searched_id: 99 }
      )
    end
  end

  describe 'inheritance' do
    it 'allows child classes to access the complete method' do
      result = TestServiceV2.call(should_complete: true)
      expect(result.completed?).to be true
    end

    it 'allows child classes to access the decline method' do
      result = TestServiceV2.call(should_complete: false)
      expect(result.completed?).to be false
    end

    it 'allows child classes to access the error! method' do
      call_error = -> { TestServiceV2.send(:new).call_error }

      expect(&call_error).to raise_error(
        a_kind_of(Servus::Error).and(
          an_object_having_attributes(
            message: 'ledger.unbalanced: error message',
            reason: an_object_having_attributes(kind: :internal),
            response: be_declined
          )
        )
      )
    end
  end
end
