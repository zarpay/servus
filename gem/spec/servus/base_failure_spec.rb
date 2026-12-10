# frozen_string_literal: true

RSpec.describe Servus::Base, 'failing with catalog codes' do
  def service(name = 'Treasury::Transfers::Create::Service', &body)
    stub_const(
      name,
      Class.new(described_class) do
        define_method(:call, &body)
      end
    )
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

      expect(result).to have_attributes(data: nil, error: have_attributes(data: have_attributes(available: 10)))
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
      klass.schema failure: { type: 'object', properties: { data: { required: ['requested'] } } }

      expect do
        klass.call
      end.to raise_error(Servus::InvalidResultError, /Invalid failure treasury.insufficient_funds.*requested/)
    end
  end

  describe '#error!' do
    it 'raises a Servus::Failure that carries the failed response' do
      klass = service { error!(:account_frozen) }

      expect { klass.call }.to raise_error(
        a_kind_of(Servus::Failure).and(
          having_attributes(
            message: 'account_frozen: Account is frozen',
            error: having_attributes(code: :account_frozen),
            response: be_failure
          )
        )
      )
    end

    it 'takes a message in place of the catalog one' do
      klass = service { error!(:account_frozen, message: 'Frozen by the crown') }

      expect { klass.call }.to raise_error(Servus::Failure, 'account_frozen: Frozen by the crown')
    end

    it 'carries no data' do
      klass = service { error!(:account_frozen, data: { by: 'crown' }) }

      expect { klass.call }.to raise_error(ArgumentError, /unknown keyword: :data/)
    end
  end

  describe 'a guard' do
    before do
      stub_const(
        'Treasury::FundedGuard',
        Class.new(Servus::Guard) do
          def verify = failure(:'treasury.insufficient_funds', data: { available: 3 })
        end
      )
    end

    it "ends the service with the guard's failure" do
      result = service { Treasury::FundedGuard.enforce! }.call

      expect(result.error.code).to eq(:'treasury.insufficient_funds')
    end

    it "fails with the catalog's message, filled from the guard's data" do
      result = service { Treasury::FundedGuard.enforce! }.call

      expect(result).to be_service_failure.with_message('Only 3 gold dragons available').with_data(available: 3)
    end
  end
end
