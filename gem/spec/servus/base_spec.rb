# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Base do
  # Example service for testing
  class TestServiceV2 < Servus::Base
    def initialize(should_succeed: true, data: nil)
      @should_succeed = should_succeed
      @data = data
    end

    def call
      if @should_succeed
        success(@data)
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

    it 'passes arguments to initialize' do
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

    it 'calls log_call on Logger with correct arguments' do
      data = { should_succeed: true, data: custom_data }

      allow(Servus::Support::Logger).to receive(:log_call)
        .with(TestServiceV2, data).exactly(1).times

      TestServiceV2.call(should_succeed: true, data: custom_data)

      expect(Servus::Support::Logger).to have_received(:log_call)
        .with(TestServiceV2, data).exactly(1).times
    end

    it 'calls log_result on Logger with correct arguments' do
      allow(Servus::Support::Logger).to receive(:log_result)
        .with(TestServiceV2, an_instance_of(Servus::Response), an_instance_of(Float))
        .exactly(1).times

      TestServiceV2.call(should_succeed: true, data: custom_data)

      expect(Servus::Support::Logger).to have_received(:log_result)
        .with(TestServiceV2, an_instance_of(Servus::Response), an_instance_of(Float))
        .exactly(1).times
    end

    it 'calls log_failure on Logger with correct arguments' do
      allowed_instance = an_instance_of(Servus::Error)

      allow(Servus::Support::Logger).to receive(:log_failure)
        .with(TestServiceV2, allowed_instance, an_instance_of(Float)).exactly(1).times

      TestServiceV2.call(should_succeed: false)

      expect(Servus::Support::Logger).to have_received(:log_failure)
        .with(TestServiceV2, allowed_instance, an_instance_of(Float)).exactly(1).times
    end

    it 'calls log_exception on Logger with correct arguments' do
      allow(Servus::Support::Logger).to receive(:log_exception)
        .with(TestServiceV2, an_instance_of(StandardError)).exactly(1).times

      # Raise an exception to test the error handling
      allow(Servus::Schema::Validator).to receive(:validate_arguments!).and_raise(StandardError)

      # Call the service and expect it to raise an exception
      expect { TestServiceV2.call(should_succeed: true, data: custom_data) }.to raise_error(StandardError)

      expect(Servus::Support::Logger).to have_received(:log_exception)
        .with(TestServiceV2, an_instance_of(StandardError)).exactly(1).times
    end
  end

  describe '#success' do
    let(:test_cases) { [nil, 'success data', { key: 'value' }, %w[array data], 123, true] }

    it 'returns an Servus::Response with success status' do
      result = TestServiceV2.call(should_succeed: true, data: 'success data')

      expect(result).to be_a(Servus::Response)
      expect(result.error).to be_nil
      expect(result.success?).to be true
      expect(result.data).to eq('success data')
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
      expect(result).to be_a(Servus::Response)
      expect(result.data).to be_nil
      expect(result.success?).to be false
      expect(result.error).to be_a(Servus::Error)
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

      expect(result.error.kind).to eq(:unavailable)
      expect(result.error.message).to eq('Unavailable')
    end

    it 'uses the catalog message of the code it names' do
      result = failure_of(:account_frozen)

      expect(result).to be_service_failure(:account_frozen).with_message('Account is frozen')
      expect(result.error.kind).to eq(:conflict)
    end

    it 'prefers a message given at the call site' do
      result = failure_of(:account_frozen, message: 'Custom message')

      expect(result.error.code).to eq(:account_frozen)
      expect(result.error.message).to eq('Custom message')
    end

    it 'carries data on the error, not on the response' do
      data = { reason: 'invalid', code: 42 }
      result = failure_of(:'records.invalid', message: 'Something failed', data: data)

      expect(result.success?).to be false
      expect(result.error.message).to eq('Something failed')
      expect(result.error.data).to eq({ reason: 'invalid', code: 42 })
      expect(result.data).to be_nil
    end

    it 'defaults the error data to nil' do
      expect(failure_of(:'records.invalid').error.data).to be_nil
    end

    it 'works with data and a catalog code' do
      result = failure_of(:'treasury.account_not_found', data: { searched_id: 99 })

      expect(result.error.kind).to eq(:not_found)
      expect(result.error.message).to eq('Account not found')
      expect(result.error.data).to eq({ searched_id: 99 })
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

      expect(&call_error).to raise_error(Servus::Failure, 'ledger.unbalanced: error message') do |failure|
        expect(failure.error.kind).to eq(:internal)
        expect(failure.response).to be_failure
      end
    end
  end
end
