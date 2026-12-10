# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Base do
  # Example service for testing
  class TestServiceV2 < Servus::Base
    # data is whatever the success should carry.
    schema arguments: {
      type: 'object',
      properties: {
        should_succeed: { type: 'boolean', default: true },
        data: {}
      }
    }

    def call
      if should_succeed
        success(data)
      else
        failure(:'records.invalid', message: 'error message')
      end
    end

    def call_error
      error!(:'ledger.unbalanced', message: 'error message')
    end
  end

  describe '.call' do
    let(:custom_data) { { key: 'value' } }

    it 'instantiates the service and calls #call' do
      result = TestServiceV2.call(should_succeed: true)
      expect(result).to be_success
    end

    it 'builds the service from its arguments' do
      result = TestServiceV2.call(should_succeed: true, data: custom_data)
      expect(result.data).to eq(custom_data)
    end

    it 'validates arguments using Validator' do
      expect(Servus::Schema::Validator).to receive(:validate_arguments!)
        .with(TestServiceV2, { should_succeed: true, data: custom_data })
        .exactly(1).times

      TestServiceV2.call(should_succeed: true, data: custom_data)
    end

    it 'returns an Servus::Response object' do
      result = TestServiceV2.call(should_succeed: true, data: custom_data)
      expect(result).to be_a(Servus::Response)
    end

    it 'validates result using Validator' do
      expect(Servus::Schema::Validator).to receive(:validate_result!)
        .with(TestServiceV2, an_instance_of(Servus::Response))
        .exactly(1).times

      TestServiceV2.call(should_succeed: true, data: custom_data)
    end

    context 'with a logger on the service' do
      let(:logger) { instance_spy(Logger) }

      before { TestServiceV2.logger = logger }
      after { TestServiceV2.logger = nil }

      it 'logs the call with its arguments' do
        TestServiceV2.call(should_succeed: true, data: custom_data)

        expect(logger).to have_received(:info)
          .with("Calling TestServiceV2 with args: #{{ should_succeed: true, data: custom_data }.inspect}").once
      end

      it 'logs a success with its duration' do
        TestServiceV2.call(should_succeed: true, data: custom_data)

        expect(logger).to have_received(:info).with(/\ATestServiceV2 succeeded in [\d.]+ms\z/).once
      end

      it 'logs a failure with its duration and error' do
        TestServiceV2.call(should_succeed: false)

        expect(logger).to have_received(:warn)
          .with(/\ATestServiceV2 failed in [\d.]+ms with error: records.invalid: error message\z/).once
      end

      context 'when the call raises' do
        before do
          allow(Servus::Schema::Validator).to receive(:validate_arguments!).and_raise(StandardError, 'kaboom')
        end

        def call_service
          TestServiceV2.call(should_succeed: true, data: custom_data)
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

  describe '#success' do
    let(:test_cases) { [nil, 'success data', { key: 'value' }, %w[array data], 123, true] }

    it 'returns an Servus::Response with success status' do
      result = TestServiceV2.call(should_succeed: true, data: 'success data')

      expect(result).to be_a(Servus::Response).and have_attributes(
        error: nil,
        success?: true,
        data: 'success data'
      )
    end

    it 'can handle different types of data' do
      test_cases.each do |data|
        result = TestServiceV2.call(should_succeed: true, data: data)
        expect(result.data).to eq(data)
      end
    end
  end

  describe '#failure' do
    let(:result) { TestServiceV2.call(should_succeed: false) }

    it 'is a Servus::Response with failure status' do
      expect(result).to be_a(Servus::Response).and have_attributes(
        data: nil,
        success?: false,
        error: a_kind_of(Servus::Error)
      )
    end

    it 'has an error with a kind, a code and a message' do
      expect(result.error.to_h)
        .to eq({ code: :'records.invalid', kind: :unprocessable, message: 'error message', data: nil })
    end

    # What +failure+ ends the service with.
    def failure_of(...)
      catch(:service_failure) { TestServiceV2.send(:new).failure(...) }
    end

    it 'ends the service: nothing after it runs' do
      service = Class.new(Servus::Base) do
        def call
          failure(:account_frozen)
          success(reached: true)
        end
      end

      expect(service.call).to be_service_failure(:account_frozen)
    end

    it 'refuses a message given in place of a code' do
      expect { failure_of('Custom message') }
        .to raise_error(Servus::Errors::UnknownCodeError, /"Custom message" is not a code/)
    end

    it 'refuses a kind given in place of a code' do
      expect { failure_of(:not_found) }
        .to raise_error(Servus::Errors::UnknownCodeError, /It is a kind/)
    end

    it 'refuses a short code, and suggests the full one' do
      expect { failure_of(:insufficient_funds, data: { available: 1 }) }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"treasury.insufficient_funds"/)
    end

    it 'uses the kind in words when the entry has no message' do
      result = failure_of(:'ledger.unavailable')

      expect(result.error).to have_attributes(kind: :unavailable, message: 'Unavailable')
    end

    it 'uses the catalog message of the code it names' do
      result = failure_of(:account_frozen)

      catalog_failure = be_service_failure(:account_frozen).with_message('Account is frozen')

      expect(result).to catalog_failure.and(have_attributes(error: an_object_having_attributes(kind: :conflict)))
    end

    it 'prefers a message given at the call site' do
      result = failure_of(:account_frozen, message: 'Custom message')

      expect(result.error).to have_attributes(code: :account_frozen, message: 'Custom message')
    end

    it 'carries data on the error, not on the response' do
      data   = { reason: 'invalid', code: 42 }
      result = failure_of(:'records.invalid', message: 'Something failed', data: data)

      expect(result).to have_attributes(
        success?: false,
        data: nil,
        error: an_object_having_attributes(
          message: 'Something failed',
          data: { reason: 'invalid', code: 42 }
        )
      )
    end

    it 'defaults the error data to nil' do
      expect(failure_of(:'records.invalid').error.data).to be_nil
    end

    it 'works with data and a catalog code' do
      result = failure_of(:'treasury.account_not_found', data: { searched_id: 99 })

      expect(result.error).to have_attributes(
        kind: :not_found,
        message: 'Account not found',
        data: { searched_id: 99 }
      )
    end
  end

  describe 'inheritance' do
    it 'allows child classes to access success method' do
      result = TestServiceV2.call(should_succeed: true)
      expect(result.success?).to be true
    end

    it 'allows child classes to access failure method' do
      result = TestServiceV2.call(should_succeed: false)
      expect(result.success?).to be false
    end

    it 'allows child classes to access error method' do
      call_error = -> { TestServiceV2.send(:new).call_error }

      expect(&call_error).to raise_error(
        a_kind_of(Servus::Failure).and(
          an_object_having_attributes(
            message: 'ledger.unbalanced: error message',
            error: an_object_having_attributes(kind: :internal),
            response: be_failure
          )
        )
      )
    end
  end
end
