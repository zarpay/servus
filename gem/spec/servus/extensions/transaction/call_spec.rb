# frozen_string_literal: true

require 'spec_helper'
require 'active_record'
require 'servus/extensions/transaction/ext'

RSpec.describe Servus::Extensions::Transaction::Call do
  before(:all) do
    unless ActiveRecord::Base.connected?
      ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: ':memory:')
    end
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define { create_table(:ledger_rows, if_not_exists: true) { |t| t.integer :amount } }
    stub = Class.new(ActiveRecord::Base) { self.table_name = 'ledger_rows' }
    Object.const_set(:TransactionLedgerRow, stub)
  end

  after(:all) do
    Object.send(:remove_const, :TransactionLedgerRow)
  end

  before { TransactionLedgerRow.delete_all }

  let(:frozen_guard) do
    Class.new(Servus::Guard) { def verify = failure(:account_frozen) }
  end

  def service(&body)
    Class.new(Servus::Base) do
      include Servus::Extensions::Transaction::Call

      define_method(:call, &body)
    end
  end

  it 'commits the block and returns what it returned when nothing fails' do
    klass = service do
      row = transaction { TransactionLedgerRow.create!(amount: 5) }
      success(id: row.id)
    end

    expect(klass.call).to be_success
    expect(TransactionLedgerRow.count).to eq(1)
  end

  it 'rolls back and ends the service when failure is called inside it' do
    klass = service do
      transaction do
        TransactionLedgerRow.create!(amount: 5)
        failure(:account_frozen)
      end
      success(reached: true)
    end

    expect(klass.call).to be_service_failure(:account_frozen)
    expect(TransactionLedgerRow.count).to eq(0)
  end

  it "rolls back when a guard's enforce! ends the service inside it" do
    guard = frozen_guard
    klass = service do
      transaction do
        TransactionLedgerRow.create!(amount: 5)
        guard.enforce!
      end
    end

    expect(klass.call).to be_service_failure(:account_frozen)
    expect(TransactionLedgerRow.count).to eq(0)
  end

  it 'rolls back only its own writes inside a transaction the caller opened' do
    klass = service do
      transaction do
        TransactionLedgerRow.create!(amount: 5)
        failure(:account_frozen)
      end
    end

    ActiveRecord::Base.transaction do
      TransactionLedgerRow.create!(amount: 1)
      expect(klass.call).to be_service_failure(:account_frozen)
    end

    expect(TransactionLedgerRow.pluck(:amount)).to eq([1])
  end

  it 'rolls back when the block raises, and lets the exception through' do
    klass = service do
      transaction do
        TransactionLedgerRow.create!(amount: 5)
        raise ArgumentError, 'boom'
      end
    end

    expect { klass.call }.to raise_error(ArgumentError, 'boom')
    expect(TransactionLedgerRow.count).to eq(0)
  end

  it 'is private, so only the service runs it' do
    expect(service { success({}) }.private_method_defined?(:transaction)).to be(true)
  end
end
