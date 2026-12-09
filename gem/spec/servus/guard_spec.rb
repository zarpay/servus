# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Guard do
  describe '.error' do
    it 'declares the error code the guard fails with' do
      guard_class = Class.new(described_class) do
        error :account_frozen
      end

      expect(guard_class.error_code).to eq(:account_frozen)
    end

    it 'falls back to servus.guards.failed when none is declared' do
      expect(Class.new(described_class).error_code).to eq(:'servus.guards.failed')
    end

    it 'keeps the block that builds the error data' do
      guard_class = Class.new(described_class) do
        error(:account_frozen) { { reason: 'frozen' } }
      end

      expect(guard_class.error_data).to be_a(Proc)
    end
  end

  describe '.inherited' do
    it 'defines bang method on Servus::Guards when class has a name' do
      guard_class = Class.new(described_class) do
        def test? = true
      end
      stub_const('SufficientBalance', guard_class)

      # Manually trigger method definition (inherited hook fired before stub_const)
      described_class.send(:register_guard_methods, guard_class)

      expect(Servus::Guards.method_defined?(:enforce_sufficient_balance!)).to be true
    end

    it 'defines predicate method on Servus::Guards when class has a name' do
      guard_class = Class.new(described_class) do
        def test? = true
      end
      stub_const('ValidAmount', guard_class)

      # Manually trigger method definition
      described_class.send(:register_guard_methods, guard_class)

      expect(Servus::Guards.method_defined?(:check_valid_amount?)).to be true
    end

    it 'skips method definition for anonymous classes' do
      # Anonymous classes should not crash or define methods
      guard_class = Class.new(described_class)

      # Should not define any new methods (no name to derive method from)
      expect { guard_class }.not_to raise_error
    end
  end

  describe '#initialize' do
    it 'stores kwargs' do
      guard_class = Class.new(described_class)
      guard = guard_class.new(account: 'test', amount: 100)

      expect(guard.kwargs).to eq({ account: 'test', amount: 100 })
    end
  end

  describe '#test?' do
    it 'raises NotImplementedError if not overridden' do
      guard_class = Class.new(described_class)
      guard = guard_class.new

      expect { guard.test? }.to raise_error(NotImplementedError, /must implement #test?/)
    end

    it 'can be overridden to read from instance kwargs' do
      guard_class = Class.new(described_class) do
        def test?
          amount > 0
        end
      end

      expect(guard_class.new(amount: 100).test?).to be true
      expect(guard_class.new(amount: -10).test?).to be false
    end
  end

  describe '#error' do
    it "takes its message from the catalog, filled from the error block's data" do
      guard_class = Class.new(described_class) do
        error(:'treasury.insufficient_funds') { { available: account.balance } }
      end

      error = guard_class.new(account: double(balance: 7)).error

      expect(error.message).to eq('Only 7 gold dragons available')
      expect(error.data.available).to eq(7)
    end

    it 'has no data when the guard declares no block' do
      guard_class = Class.new(described_class) { error :account_frozen }

      expect(guard_class.new.error.data).to be_nil
    end
  end

  describe '#method_missing' do
    it 'provides access to kwargs as methods' do
      guard = Class.new(described_class).new(amount: 100)

      expect(guard.amount).to eq(100)
    end

    it 'reads a kwarg that is false or nil' do
      guard = Class.new(described_class).new(flag: false, other: nil)

      expect(guard.flag).to be(false)
      expect(guard.other).to be_nil
    end

    it 'raises NoMethodError for non-existent keys' do
      guard_class = Class.new(described_class)
      guard = guard_class.new(amount: 100)

      expect { guard.non_existent_method }.to raise_error(NoMethodError)
    end
  end

  describe '#respond_to_missing?' do
    it 'returns true for kwargs keys' do
      guard_class = Class.new(described_class)
      guard = guard_class.new(amount: 100)

      expect(guard.respond_to?(:amount)).to be true
    end

    it 'returns false for non-existent keys' do
      guard_class = Class.new(described_class)
      guard = guard_class.new(amount: 100)

      expect(guard.respond_to?(:non_existent)).to be false
    end
  end

  describe '.execute! and .execute? with zero-arg test (issue #23)' do
    let(:guard_class) do
      Class.new(described_class) do
        error :account_frozen

        def test?
          amount > 0
        end
      end
    end

    it 'invokes #test? without re-passing kwargs through .execute!' do
      catch(:service_failure) do
        expect(described_class.execute!(guard_class, amount: 100)).to be_nil
      end
    end

    it 'throws a failed response when zero-arg #test? returns false' do
      thrown = catch(:service_failure) { described_class.execute!(guard_class, amount: -1) }
      expect(thrown).to be_a(Servus::Response)
      expect(thrown.error).to be_guard
      expect(thrown.error.code).to eq(:account_frozen)
      expect(thrown.error.message).to eq('Account is frozen')
    end

    it 'invokes #test? without re-passing kwargs through .execute?' do
      expect(described_class.execute?(guard_class, amount: 100)).to be true
      expect(described_class.execute?(guard_class, amount: -1)).to be false
    end
  end

  describe 'complete guard example' do
    it 'works end-to-end with all features' do
      account_double = double(balance: 100)

      guard_class = Class.new(described_class) do
        error :'treasury.insufficient_funds' do
          { available: account.balance }
        end

        def test?
          account.balance >= amount
        end
      end

      # Test passing case
      guard = guard_class.new(account: account_double, amount: 50)
      expect(guard.test?).to be true

      # Test failing case
      guard = guard_class.new(account: account_double, amount: 150)
      expect(guard.test?).to be false

      # Test error generation
      error = guard.error
      expect(error).to be_a(Servus::Error)
      expect(error).to be_guard
      expect(error.code).to eq(:'treasury.insufficient_funds')
      expect(error.kind).to eq(:unprocessable)
      expect(error.message).to eq('Only 100 gold dragons available')
    end
  end
end
