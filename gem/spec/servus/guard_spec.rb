# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Guard do
  # Passes when the account holds at least the amount; fails with
  # treasury.insufficient_funds, whose message interpolates `available`.
  let(:funds_guard) do
    Class.new(described_class) do
      def initialize(balance:, amount:)
        @balance = balance
        @amount = amount
      end

      def verify
        return if @balance >= @amount

        refuse
      end

      private

      # failure ends the guard from any of its methods, not only verify.
      def refuse
        failure(:'treasury.insufficient_funds', data: { available: @balance })
      end
    end
  end

  def service_using(guard, &body)
    Class.new(Servus::Base) do
      define_method(:guard) { guard }
      define_method(:call, &body)
    end
  end

  describe '.check?' do
    it 'is true when the guard passes' do
      expect(funds_guard.check?(balance: 10, amount: 5)).to be(true)
    end

    it 'is false when it does not, and ends nothing' do
      expect(funds_guard.check?(balance: 1, amount: 5)).to be(false)
    end

    it 'raises for an argument the guard does not take' do
      expect { funds_guard.check?(balance: 1, amont: 5) }.to raise_error(ArgumentError, /amount|amont/)
    end
  end

  describe '.enforce!' do
    it 'returns nil when the guard passes' do
      expect(funds_guard.enforce!(balance: 10, amount: 5)).to be_nil
    end

    it 'ends the service with the guard failure' do
      service = service_using(funds_guard) do
        guard.enforce!(balance: 1, amount: 5)
        success(reached: true)
      end

      result = service.call

      expect(result).to be_service_failure(:'treasury.insufficient_funds').with_data(available: 1)
      expect(result.error.message).to eq('Only 1 gold dragons available')
    end

    it 'ends the service from a private method it calls' do
      service = service_using(funds_guard) do
        check_funds
        success(reached: true)
      end
      service.class_eval do
        private

        def check_funds = guard.enforce!(balance: 1, amount: 5)
      end

      expect(service.call).to be_service_failure(:'treasury.insufficient_funds')
    end

    it 'ends the service from a rescue_from block' do
      guard = funds_guard
      service = service_using(guard) { raise ArgumentError }
      service.rescue_from(ArgumentError) { |_| guard.enforce!(balance: 1, amount: 5) }

      result = service.call
      expect(result).to be_service_failure(:'treasury.insufficient_funds')
      expect(result.error.cause).to be_a(ArgumentError)
    end

    it "fails a guard that enforces another inside verify with the inner guard's failure" do
      inner = funds_guard
      outer = Class.new(described_class) do
        define_method(:verify) { inner.enforce!(balance: 1, amount: 5) }
      end

      expect(outer.check?).to be(false)
      expect(service_using(outer) { guard.enforce! }.call).to be_service_failure(:'treasury.insufficient_funds')
    end

    it 'raises Servus::Failure outside a service, where there is nothing to end' do
      expect { funds_guard.enforce!(balance: 1, amount: 5) }
        .to raise_service_failure(:'treasury.insufficient_funds')
    end

    it 'leaves a throw that is not its own alone' do
      expect { catch(:other) { funds_guard.enforce!(balance: 1, amount: 5) } }
        .to raise_error(Servus::Failure)
    end
  end

  describe '#failure' do
    it 'takes a message of its own over the catalog' do
      guard = Class.new(described_class) do
        def verify = failure(:account_frozen, message: 'Frozen by decree')
      end

      expect(guard.check?).to be(false)
      expect { guard.enforce! }.to raise_error(Servus::Failure) { |failure|
        expect(failure.error.message).to eq('Frozen by decree')
      }
    end

    it 'lets one guard fail with more than one code' do
      guard = Class.new(described_class) do
        def initialize(state:) = @state = state

        def verify
          failure(:account_frozen) if @state == :frozen
          failure(:'treasury.account_not_found') if @state == :missing
        end
      end

      expect { guard.enforce!(state: :frozen) }.to raise_service_failure(:account_frozen)
      expect { guard.enforce!(state: :missing) }.to raise_service_failure(:'treasury.account_not_found')
      expect(guard.check?(state: :open)).to be(true)
    end

    it 'raises for a code the catalog does not have' do
      guard = Class.new(described_class) do
        def verify = failure(:insufficient_funds)
      end

      expect { guard.check? }.to raise_error(Servus::Errors::UnknownCodeError, /Did you mean/)
    end

    it "is checked against the entry's data schema when a service fails with it" do
      guard = Class.new(described_class) do
        def verify = failure(:'treasury.insufficient_funds', data: { available: 'none' })
      end
      service = service_using(guard) { guard.enforce! }

      expect { service.call }.to raise_error(Servus::InvalidResultError)
    end

    it 'is not a public method' do
      expect(Class.new(described_class).new).not_to respond_to(:failure)
    end
  end

  describe '#verify' do
    it 'must be implemented' do
      expect { Class.new(described_class).check? }.to raise_error(NotImplementedError, /must implement #verify/)
    end
  end

  it 'adds no methods to services' do
    names = (Servus::Base.private_instance_methods + Servus::Base.instance_methods).map(&:to_s)

    expect(names.grep(/\A(enforce|check)_/)).to be_empty
  end
end
