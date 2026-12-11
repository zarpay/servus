# frozen_string_literal: true

RSpec.describe Servus::Response do
  describe '.new' do
    it 'builds a completion that carries data and no reason' do
      response = described_class.new(data: { id: 1 })

      expect(response).to have_attributes(completed?: true, data: have_attributes(id: 1), reason: nil)
    end

    context 'with a reason' do
      let(:reason) { Servus::Codes.build(:'treasury.account_not_found', data: { id: 1 }) }
      let(:response) { described_class.new(reason: reason) }

      it 'builds a decline that carries the reason and no data' do
        expect(response).to have_attributes(declined?: true, reason: equal(reason), data: nil)
      end

      it "keeps the reason's data readable through the response" do
        expect(response.reason.data.id).to eq(1)
      end
    end
  end

  describe '#completed?' do
    it 'returns true for a completed response' do
      response = described_class.new(data: { user: 'Alice' })
      expect(response.completed?).to be true
    end

    it 'returns false for a declined response' do
      reason   = Servus::Codes.build(:'records.invalid', message: 'invalid')
      response = described_class.new(reason: reason)
      expect(response.completed?).to be false
    end
  end

  describe '#declined?' do
    it 'returns true for a declined response' do
      reason   = Servus::Codes.build(:'records.invalid', message: 'invalid')
      response = described_class.new(reason: reason)
      expect(response.declined?).to be true
    end

    it 'returns false for a completed response' do
      response = described_class.new(data: { result: 'ok' })
      expect(response.declined?).to be false
    end
  end

  describe '#data wrapping' do
    it 'wraps Hash data in a DataObject' do
      response = described_class.new(data: { user: 'Alice' })
      expect(response.data).to be_a(Servus::Support::DataObject)
    end

    it 'returns nil when data is nil' do
      reason   = Servus::Codes.build(:'records.invalid', message: 'invalid')
      response = described_class.new(reason: reason)
      expect(response.data).to be_nil
    end

    it 'returns non-Hash data unchanged' do
      response = described_class.new(data: 'plain string')
      expect(response.data).to be_an_instance_of(String).and eq('plain string')
    end

    it 'supports accessor-style access through data' do
      response = described_class.new(data: { user: 'Alice', token: 'abc123' })
      expect(response.data).to have_attributes(user: 'Alice', token: 'abc123')
    end

    it 'does not delegate data keys to the response itself' do
      response = described_class.new(data: { user: 'Alice' })
      expect { response.user }.to raise_error(NoMethodError)
    end
  end
end
