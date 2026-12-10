# frozen_string_literal: true

RSpec.describe Servus::Response do
  describe '.new' do
    it 'builds a success that carries data and no error' do
      response = described_class.new(data: { id: 1 })

      expect(response).to be_success
      expect(response.data.id).to eq(1)
      expect(response.error).to be_nil
    end

    it 'builds a failure that carries the error and no data' do
      error    = Servus::Errors.build(:'treasury.account_not_found', data: { id: 1 })
      response = described_class.new(error: error)

      expect(response).to be_failure
      expect(response.error).to equal(error)
      expect(response.data).to be_nil
      expect(response.error.data.id).to eq(1)
    end
  end

  describe '#success?' do
    it 'returns true for a successful response' do
      response = described_class.new(data: { user: 'Alice' })
      expect(response.success?).to be true
    end

    it 'returns false for a failed response' do
      error    = Servus::Errors.build(:'records.invalid', message: 'error')
      response = described_class.new(error: error)
      expect(response.success?).to be false
    end
  end

  describe '#failure?' do
    it 'returns true for a failed response' do
      error    = Servus::Errors.build(:'records.invalid', message: 'error')
      response = described_class.new(error: error)
      expect(response.failure?).to be true
    end

    it 'returns false for a successful response' do
      response = described_class.new(data: { result: 'ok' })
      expect(response.failure?).to be false
    end
  end

  describe '#data wrapping' do
    it 'wraps Hash data in a DataObject' do
      response = described_class.new(data: { user: 'Alice' })
      expect(response.data).to be_a(Servus::Support::DataObject)
    end

    it 'returns nil when data is nil' do
      error    = Servus::Errors.build(:'records.invalid', message: 'error')
      response = described_class.new(error: error)
      expect(response.data).to be_nil
    end

    it 'returns non-Hash data unchanged' do
      response = described_class.new(data: 'plain string')
      expect(response.data).to eq('plain string')
      expect(response.data).not_to be_a(Servus::Support::DataObject)
    end

    it 'supports accessor-style access through data' do
      response = described_class.new(data: { user: 'Alice', token: 'abc123' })
      expect(response.data.user).to eq('Alice')
      expect(response.data.token).to eq('abc123')
    end

    it 'does not delegate data keys to the response itself' do
      response = described_class.new(data: { user: 'Alice' })
      expect { response.user }.to raise_error(NoMethodError)
    end
  end
end
