# frozen_string_literal: true

RSpec.describe Servus::Failure do
  let(:response) { Servus::Response.new(error: Servus::Errors.build(:'treasury.account_not_found')) }

  describe '.for' do
    subject(:failure) { described_class.for(response) }

    it 'builds the subclass for the kind of the error' do
      expect(failure).to be_a(Servus::Failure::NotFound)
    end

    it 'carries the response, its error and the status of the kind' do
      expect(failure).to have_attributes(response: response, error: response.error, status: 404)
    end

    it 'reads as the code and the message' do
      expect(failure.message).to eq('treasury.account_not_found: Account not found')
    end
  end

  describe '.class_for' do
    it 'gives the same subclass every time' do
      expect(described_class.class_for(:rate_limited)).to be(described_class.class_for(:rate_limited))
    end

    it 'names the subclass after the kind' do
      expect(described_class.class_for(:legal_hold).name).to eq('Servus::Failure::LegalHold')
    end
  end

  describe '.statuses' do
    it 'maps each subclass, by name, to the status of its kind' do
      expect(described_class.statuses).to include(
        'Servus::Failure::NotFound' => 404,
        'Servus::Failure::LegalHold' => 451
      )
    end
  end

  it 'is what error! raises, so a service failure can be rescued by kind' do
    service = Class.new(Servus::Base) { define_method(:call) { error!(:account_frozen) } }

    expect { service.call }.to raise_error(Servus::Failure::Conflict)
  end
end
