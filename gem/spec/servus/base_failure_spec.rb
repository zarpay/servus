# frozen_string_literal: true

RSpec.describe Servus::Base, 'failing with catalog codes' do
  def service(name = 'Treasury::Transfers::Create::Service', &body)
    stub_const(name, Class.new(described_class) do
      define_method(:call, &body)
    end)
  end

  describe '#failure' do
    it 'fails with the full code of a catalog entry' do
      result = service { failure(:'treasury.insufficient_funds', data: { available: 10 }) }.call

      expect(result).to be_service_failure(:'treasury.insufficient_funds')
        .with_message('Only 10 gold dragons available').with_data(available: 10)
    end

    it 'fails with a full code from anywhere' do
      expect(service { failure(:'payments.card.declined') }.call).to be_service_failure(:'payments.card.declined')
    end

    it 'keeps failure detail on the error, leaving the response data nil' do
      result = service { failure(:'treasury.insufficient_funds', data: { available: 10 }) }.call

      expect(result.data).to be_nil
      expect(result.error.data.available).to eq(10)
    end

    it 'raises for a code that is in no catalog file' do
      expect { service { failure(:no_such_code) }.call }.to raise_error(Servus::Errors::UnknownCodeError)
    end

    it 'raises for a short code, even inside the namespace it is in' do
      expect { service { failure(:insufficient_funds, data: { available: 10 }) }.call }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"treasury.insufficient_funds"/)
    end
  end

  describe 'the data schema of a catalog entry' do
    it 'raises when the data breaks it' do
      expect { service { failure(:'treasury.insufficient_funds', data: { available: 'ten' }) }.call }
        .to raise_error(Servus::InvalidResultError, %r{error treasury.insufficient_funds.*`/available`})
    end

    it 'applies alongside the failure schema of the service' do
      klass = service { failure(:'treasury.insufficient_funds', data: { available: 10 }) }
      klass.schema failure: { type: 'object', required: ['requested'] }

      expect { klass.call }.to raise_error(Servus::InvalidResultError, /Invalid failure structure.*requested/)
    end
  end

  describe '#error!' do
    it 'raises a Servus::Failure that carries the failed response' do
      klass = service { error!(:account_frozen) }

      expect { klass.call }.to raise_error(Servus::Failure, 'account_frozen: Account is frozen') do |failure|
        expect(failure.error.code).to eq(:account_frozen)
        expect(failure.response).to be_failure
      end
    end
  end

  describe 'a guard' do
    before do
      stub_const('Treasury::FundedGuard', Class.new(Servus::Guard) do
        error(:'treasury.insufficient_funds') { { available: 3 } }
        def test? = false
      end)
    end

    it 'fails with the code it declares' do
      error = Treasury::FundedGuard.new.error

      expect(error.code).to eq(:'treasury.insufficient_funds')
      expect(error).to be_guard
    end

    it "fails with the catalog's message, filled from the data its error block returns" do
      error = Treasury::FundedGuard.new.error

      expect(error.message).to eq('Only 3 gold dragons available')
      expect(error.data.available).to eq(3)
    end

    it 'fails with servus.guards.failed when it declares no code' do
      guard = stub_const('PlainGuard', Class.new(Servus::Guard) { def test? = false })

      expect(guard.new.error.code).to eq(:'servus.guards.failed')
    end
  end
end
