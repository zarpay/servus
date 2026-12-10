# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Guard do
  # Passes when the account holds at least the amount; fails with
  # treasury.insufficient_funds, whose message interpolates `available`.
  let(:funds_guard) do
    Class.new(described_class) do
      schema arguments: {
        type: 'object',
        required: %w[balance amount],
        properties: {
          balance: { type: 'integer' },
          amount: { type: 'integer' }
        }
      }

      def verify
        return if balance >= amount

        refuse
      end

      private

      # failure ends the guard from any of its methods, not only verify.
      def refuse
        failure(:'treasury.insufficient_funds', data: { available: balance })
      end
    end
  end

  def service_using(guard, &body)
    Class.new(Servus::Base) do
      define_method(:guard) { guard }
      define_method(:call, &body)
    end
  end

  describe '.passes?' do
    it 'is true when the guard passes' do
      expect(funds_guard.passes?(balance: 10, amount: 5)).to be(true)
    end

    it 'is false when it does not, and ends nothing' do
      expect(funds_guard.passes?(balance: 1, amount: 5)).to be(false)
    end

    it 'raises for an argument the guard does not take' do
      expect { funds_guard.passes?(balance: 1, amount: 5, amont: 5) }
        .to raise_error(ArgumentError, /unknown keyword: :amont/)
    end

    it 'raises for arguments that break the schema' do
      expect { funds_guard.passes?(balance: 1) }.to raise_error(Servus::InvalidArgumentsError)
    end
  end

  describe '.enforce!' do
    it 'returns nil when the guard passes' do
      expect(funds_guard.enforce!(balance: 10, amount: 5)).to be_nil
    end

    it 'raises for arguments that break the schema' do
      expect { funds_guard.enforce!(balance: 1, amount: 'five') }.to raise_error(Servus::InvalidArgumentsError)
    end

    it 'ends the service with the guard failure' do
      service = service_using(funds_guard) do
        guard.enforce!(balance: 1, amount: 5)
        success(reached: true)
      end

      result = service.call

      expect(result).to be_service_failure(:'treasury.insufficient_funds')
        .with_data(available: 1)
        .with_message('Only 1 gold dragons available')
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

    context 'when enforced from a rescue_from block' do
      let(:result) do
        guard   = funds_guard
        service = service_using(guard) { raise ArgumentError }
        service.rescue_from(ArgumentError) { |_| guard.enforce!(balance: 1, amount: 5) }
        service.call
      end

      it 'ends the service with the guard failure' do
        expect(result).to be_service_failure(:'treasury.insufficient_funds')
      end

      it 'keeps the rescued exception as the cause' do
        expect(result.error.cause).to be_a(ArgumentError)
      end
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
    context 'with a message of its own' do
      let(:guard) do
        Class.new(described_class) do
          def verify = failure(:account_frozen, message: 'Frozen by decree')
        end
      end

      it 'fails the guard' do
        expect(guard.passes?).to be(false)
      end

      it 'takes that message over the catalog' do
        expect { guard.enforce! }
          .to raise_error(
            a_kind_of(Servus::Failure).and(having_attributes(error: having_attributes(message: 'Frozen by decree')))
          )
      end
    end

    context 'with more than one code' do
      let(:guard) do
        Class.new(described_class) do
          schema arguments: {
            type: 'object',
            required: %w[state],
            properties: {
              state: { type: 'string' }
            }
          }

          def verify
            failure(:account_frozen) if state == 'frozen'
            failure(:'treasury.account_not_found') if state == 'missing'
          end
        end
      end

      it 'fails with the first code when its condition holds' do
        expect { guard.enforce!(state: 'frozen') }.to raise_service_failure(:account_frozen)
      end

      it 'fails with the second code when its condition holds' do
        expect { guard.enforce!(state: 'missing') }.to raise_service_failure(:'treasury.account_not_found')
      end

      it 'passes when neither condition holds' do
        expect(guard.passes?(state: 'open')).to be(true)
      end
    end

    it 'raises for a code the catalog does not have' do
      guard = Class.new(described_class) do
        def verify = failure(:insufficient_funds)
      end

      expect { guard.passes? }.to raise_error(Servus::Errors::UnknownCodeError, /Did you mean/)
    end

    it "is checked against the entry's data schema when a service fails with it" do
      guard = Class.new(described_class) do
        def verify = failure(:'treasury.insufficient_funds', data: { available: 'none' })
      end
      service = service_using(guard) { guard.enforce! }

      expect { service.call }.to raise_error(Servus::InvalidResultError)
    end

    it 'is not a public method' do
      expect(Class.new(described_class).send(:new)).not_to respond_to(:failure)
    end
  end

  describe '.new' do
    it 'is private: a guard is run through enforce! and passes?' do
      expect { Class.new(described_class).new }.to raise_error(NoMethodError, /private method/)
    end
  end

  describe '#verify' do
    it 'must be implemented' do
      expect { Class.new(described_class).passes? }.to raise_error(NotImplementedError, /must implement #verify/)
    end
  end

  it 'adds no methods to services' do
    names = (Servus::Base.private_instance_methods + Servus::Base.instance_methods).map(&:to_s)

    expect(names.grep(/\A(enforce|check)_/)).to be_empty
  end
end
