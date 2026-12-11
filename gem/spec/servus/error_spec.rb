# frozen_string_literal: true

RSpec.describe Servus::Error do
  let(:response) { Servus::Response.new(reason: Servus::Codes.build(:'treasury.account_not_found')) }

  describe '.for' do
    subject(:error) { described_class.for(response) }

    it 'builds the subclass for the kind of the reason' do
      expect(error).to be_a(Servus::Error::NotFound)
    end

    it 'carries the response, its reason and the status of the kind' do
      expect(error).to have_attributes(response: response, reason: response.reason, status: 404)
    end

    it 'reads as the code and the message' do
      expect(error.message).to eq('treasury.account_not_found: Account not found')
    end
  end

  describe '.class_for' do
    it 'gives the same subclass every time' do
      expect(described_class.class_for(:rate_limited)).to be(described_class.class_for(:rate_limited))
    end

    it 'names the subclass after the kind' do
      expect(described_class.class_for(:legal_hold).name).to eq('Servus::Error::LegalHold')
    end
  end

  describe '.statuses' do
    it 'maps each subclass, by name, to the status of its kind' do
      expect(described_class.statuses).to include(
        'Servus::Error::NotFound' => 404,
        'Servus::Error::LegalHold' => 451
      )
    end
  end

  it 'is what error! raises, so it can be rescued by kind' do
    service = Class.new(Servus::Base) { define_method(:call) { error!(:account_frozen) } }

    expect { service.call }.to raise_error(Servus::Error::Conflict)
  end
end
