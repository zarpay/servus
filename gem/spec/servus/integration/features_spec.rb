# frozen_string_literal: true

require 'spec_helper'
require 'spec_support/memory_database'
require 'servus/extensions/lazily'

require 'spec_support/integration_app'

RSpec.describe 'Feature integration' do
  before do
    User.delete_all
    Order.delete_all
  end

  let(:alice) { User.create!(email: 'alice@example.com', name: 'Alice', balance: 500) }
  let(:bob) { User.create!(email: 'bob@example.com', name: 'Bob', balance: 10) }
  let(:order) { Order.create!(user: alice, total: 99.99) }

  describe 'ProcessPayment' do
    context 'with IDs (async-compatible)' do
      subject(:result) { Integration::ProcessPayment.call(user: alice.id, order: order.id) }

      it 'resolves the records lazily and completes' do
        expect(result).to be_completed
      end

      it 'returns its validated result as a DataObject' do
        expect(result.data).to be_a(Servus::Support::DataObject)
      end

      it 'exposes the result through accessors' do
        expect(result.data).to have_attributes(charged_amount: 99.99, user_name: 'Alice')
      end

      it 'exposes the result by key' do
        expect(result.data[:charged_amount]).to eq(99.99)
      end
    end

    context 'with loaded instances (sync, no extra queries)' do
      subject(:result) { Integration::ProcessPayment.call(user: loaded_user, order: loaded_order) }

      let!(:loaded_user) { alice }
      let!(:loaded_order) { order }

      before do
        allow(User).to receive(:find).and_call_original
        allow(Order).to receive(:find).and_call_original
      end

      it 'does not query for the user' do
        result

        expect(User).not_to have_received(:find)
      end

      it 'does not query for the order' do
        result

        expect(Order).not_to have_received(:find)
      end

      it 'uses the instances directly' do
        expect(result).to have_attributes(completed?: true, data: have_attributes(charged_amount: 99.99))
      end
    end

    context 'with insufficient balance' do
      subject(:result) { Integration::ProcessPayment.call(user: bob.id, order: order.id) }

      it 'declines with the unprocessable kind and its message' do
        expect(result).to be_declined(kind: :unprocessable).with_message('Insufficient funds')
      end

      it 'has no result data' do
        expect(result.data).to be_nil
      end

      it 'returns its validated decline data as a DataObject' do
        expect(result.reason.data).to be_a(Servus::Support::DataObject)
      end

      it 'exposes the decline data through accessors' do
        expect(result.reason.data).to have_attributes(reason: 'insufficient_balance', balance: 10.0)
      end

      it 'exposes the decline data by key' do
        expect(result.reason.data[:reason]).to eq('insufficient_balance')
      end
    end

    context 'with nil user' do
      it 'raises NotFoundError before any database query' do
        expect do
          Integration::ProcessPayment.call(user: nil, order: order.id)
        end.to raise_error(
          Servus::Extensions::Lazily::Errors::NotFoundError,
          /user was nil/
        )
      end
    end

    context 'with nonexistent record' do
      it 'raises ActiveRecord::RecordNotFound' do
        expect do
          Integration::ProcessPayment.call(user: 999_999, order: order.id)
        end.to raise_error(ActiveRecord::RecordNotFound)
      end
    end
  end

  describe 'NotifyUsers' do
    context 'with custom column lookup and array input' do
      it 'resolves sender by email and recipients by ID array' do
        result = Integration::NotifyUsers.call(
          sender: alice.email,
          recipients: [alice.id, bob.id],
          message: 'Hello everyone'
        )

        expect(result).to have_attributes(
          completed?: true,
          data: have_attributes(from: 'alice@example.com', to_count: 2, message: 'Hello everyone')
        )
      end
    end

    context 'with loaded sender instance (skips find_by!)' do
      subject(:result) do
        Integration::NotifyUsers.call(
          sender: loaded_alice,
          recipients: [loaded_alice.id, bob.id],
          message: 'Hello'
        )
      end

      let!(:loaded_alice) { alice }

      before do
        bob
        allow(User).to receive(:find_by!).and_call_original
      end

      it 'does not query for the sender' do
        result

        expect(User).not_to have_received(:find_by!)
      end

      it 'uses the instance directly' do
        expect(result).to have_attributes(completed?: true, data: have_attributes(from: 'alice@example.com'))
      end
    end

    context 'with empty recipients array' do
      it 'returns empty list without raising' do
        result = Integration::NotifyUsers.call(
          sender: alice.email,
          recipients: [],
          message: 'Hello'
        )

        expect(result).to have_attributes(completed?: true, data: have_attributes(to_count: 0))
      end
    end
  end
end
