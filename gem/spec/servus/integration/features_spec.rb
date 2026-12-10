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
      it 'resolves records lazily, validates result schema, and returns DataObject' do
        result = Integration::ProcessPayment.call(user: alice.id, order: order.id)

        expect(result).to be_success
        expect(result.data).to be_a(Servus::Support::DataObject)
        expect(result.data.charged_amount).to eq(99.99)
        expect(result.data.user_name).to eq('Alice')
        expect(result.data[:charged_amount]).to eq(99.99)
      end
    end

    context 'with loaded instances (sync, no extra queries)' do
      it 'skips database queries and uses the instances directly' do
        loaded_user  = alice
        loaded_order = order

        expect(User).not_to receive(:find)
        expect(Order).not_to receive(:find)

        result = Integration::ProcessPayment.call(user: loaded_user, order: loaded_order)

        expect(result).to be_success
        expect(result.data.charged_amount).to eq(99.99)
      end
    end

    context 'with insufficient balance' do
      it 'returns failure with validated data, correct error kind, and DataObject accessors' do
        result = Integration::ProcessPayment.call(user: bob.id, order: order.id)

        expect(result).to be_failure
        expect(result).to be_service_failure(kind: :unprocessable).with_message('Insufficient funds')
        expect(result.data).to be_nil
        expect(result.error.data).to be_a(Servus::Support::DataObject)
        expect(result.error.data.reason).to eq('insufficient_balance')
        expect(result.error.data.balance).to eq(10.0)
        expect(result.error.data[:reason]).to eq('insufficient_balance')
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

        expect(result).to be_success
        expect(result.data.from).to eq('alice@example.com')
        expect(result.data.to_count).to eq(2)
        expect(result.data.message).to eq('Hello everyone')
      end
    end

    context 'with loaded sender instance (skips find_by!)' do
      it 'uses the instance directly without querying' do
        loaded_alice = alice
        bob

        expect(User).not_to receive(:find_by!)

        result = Integration::NotifyUsers.call(
          sender: loaded_alice,
          recipients: [loaded_alice.id, bob.id],
          message: 'Hello'
        )

        expect(result).to be_success
        expect(result.data.from).to eq('alice@example.com')
      end
    end

    context 'with empty recipients array' do
      it 'returns empty list without raising' do
        result = Integration::NotifyUsers.call(
          sender: alice.email,
          recipients: [],
          message: 'Hello'
        )

        expect(result).to be_success
        expect(result.data.to_count).to eq(0)
      end
    end
  end
end
