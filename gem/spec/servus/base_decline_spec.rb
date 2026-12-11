# frozen_string_literal: true

RSpec.describe Servus::Base, 'declining with catalog codes' do
  def service(name = 'Treasury::Transfers::Create::Service', &body)
    stub_const(
      name,
      Class.new(described_class) do
        define_method(:call, &body)
      end
    )
  end

  describe '#decline' do
    it 'declines with the full code of a catalog entry' do
      result = service { decline(:'treasury.insufficient_funds', data: { available: 10 }) }.call

      expect(result).to be_declined(:'treasury.insufficient_funds')
        .with_message('Only 10 gold dragons available').with_data(available: 10)
    end

    it 'declines with a full code from anywhere' do
      expect(service { decline(:'payments.card.refused') }.call).to be_declined(:'payments.card.refused')
    end

    it 'keeps decline detail on the reason, leaving the response data nil' do
      result = service { decline(:'treasury.insufficient_funds', data: { available: 10 }) }.call

      expect(result).to have_attributes(data: nil, reason: have_attributes(data: have_attributes(available: 10)))
    end

    it 'raises for a code that is in no catalog file' do
      expect { service { decline(:no_such_code) }.call }.to raise_error(Servus::Codes::UnknownCodeError)
    end

    it 'raises for a short code, even inside the namespace it is in' do
      expect { service { decline(:insufficient_funds, data: { available: 10 }) }.call }
        .to raise_error(Servus::Codes::UnknownCodeError, /Did you mean :"treasury.insufficient_funds"/)
    end
  end

  describe 'the data schema of a catalog entry' do
    it 'raises when the data breaks it' do
      expect { service { decline(:'treasury.insufficient_funds', data: { available: 'ten' }) }.call }
        .to raise_error(Servus::InvalidResultError, %r{decline treasury.insufficient_funds.*`/available`})
    end

    it 'applies alongside the decline schema of the service' do
      klass = service { decline(:'treasury.insufficient_funds', data: { available: 10 }) }
      klass.schema decline: { type: 'object', properties: { data: { required: ['requested'] } } }

      expect do
        klass.call
      end.to raise_error(Servus::InvalidResultError, /Invalid decline treasury.insufficient_funds.*requested/)
    end
  end

  describe '#error!' do
    it 'raises a Servus::Error that carries the declined response' do
      klass = service { error!(:account_frozen) }

      expect { klass.call }.to raise_error(
        a_kind_of(Servus::Error).and(
          having_attributes(
            message: 'account_frozen: Account is frozen',
            reason: having_attributes(code: :account_frozen),
            response: be_declined
          )
        )
      )
    end

    it 'takes a message in place of the catalog one' do
      klass = service { error!(:account_frozen, message: 'Frozen by the crown') }

      expect { klass.call }.to raise_error(Servus::Error, 'account_frozen: Frozen by the crown')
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
          def verify = decline(:'treasury.insufficient_funds', data: { available: 3 })
        end
      )
    end

    it "ends the service with the guard's decline" do
      result = service { Treasury::FundedGuard.enforce! }.call

      expect(result.reason.code).to eq(:'treasury.insufficient_funds')
    end

    it "declines with the catalog's message, filled from the guard's data" do
      result = service { Treasury::FundedGuard.enforce! }.call

      expect(result).to be_declined.with_message('Only 3 gold dragons available').with_data(available: 3)
    end
  end
end
