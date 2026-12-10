# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Support::DeclaredFailures do
  let(:frozen_guard) do
    Class.new(Servus::Guard) do
      failures :account_frozen

      def verify = failure(:account_frozen)
    end
  end

  def service(&body)
    Class.new(Servus::Base) do
      define_method(:call, &body)
    end
  end

  describe 'a service that declares none' do
    it 'may fail with any catalog code' do
      expect(service { failure(:'records.invalid') }.call).to be_service_failure(:'records.invalid')
    end

    it 'reports that it declares none' do
      expect(service { success({}) }.declares_failures?).to be(false)
    end
  end

  describe 'a service that declares its failures' do
    it 'fails with a declared code' do
      klass = service { failure(:'ledger.unbalanced') }
      klass.failures :'ledger.unbalanced'

      expect(klass.call).to be_service_failure(:'ledger.unbalanced')
    end

    it 'raises UndeclaredFailureError for any other code, naming what it declares' do
      klass = service { failure(:'records.invalid') }
      klass.failures :'ledger.unbalanced'

      expect { klass.call }.to raise_error(Servus::UndeclaredFailureError,
                                           /failed with records.invalid.*lists: ledger.unbalanced/)
    end

    it 'counts an undeclared failure as an invalid result' do
      expect(Servus::UndeclaredFailureError.ancestors).to include(Servus::InvalidResultError)
    end

    it "counts a guard's declared codes as its own" do
      guard = frozen_guard
      klass = service { guard.enforce! }
      klass.failures guard

      expect(klass.failures).to eq([:account_frozen])
      expect(klass.call).to be_service_failure(:account_frozen)
    end

    it 'counts the codes its rescue_from declarations use' do
      klass = service { raise ZeroDivisionError }
      klass.failures :'ledger.unbalanced'
      klass.rescue_from ZeroDivisionError, use: :'ledger.unavailable'

      expect(klass.failures).to contain_exactly(:'ledger.unbalanced', :'ledger.unavailable')
      expect(klass.call).to be_service_failure(:'ledger.unavailable')
    end

    it 'adds to what its parent class declares' do
      parent = Class.new(Servus::Base)
      parent.failures :account_frozen
      child = Class.new(parent) { def call = failure(:account_frozen) }
      child.failures :'ledger.unbalanced'

      expect(child.failures).to contain_exactly(:account_frozen, :'ledger.unbalanced')
      expect(child.call).to be_service_failure(:account_frozen)
    end

    it 'checks a failure that ends a stream' do
      klass = Class.new(Servus::Base) do
        def call = stream { |_out| failure(:'records.invalid') }
      end
      klass.failures :'ledger.unbalanced'

      expect { klass.call.data.to_a }.to raise_error(Servus::UndeclaredFailureError)
    end

    it 'raises for a declared code the catalog does not have' do
      klass = service { success({}) }
      klass.failures :'ledger.unbalancd'

      expect { klass.failures }.to raise_error(Servus::Errors::UnknownCodeError)
    end

    it 'refuses an entry that is neither a code nor a guard' do
      expect { service { success({}) }.failures(Object) }
        .to raise_error(ArgumentError, /catalog codes, and guard classes/)
    end
  end

  describe 'a guard that declares its failures' do
    it 'raises UndeclaredFailureError when it fails with another code' do
      guard = Class.new(Servus::Guard) do
        failures :account_frozen

        def verify = failure(:'ledger.unbalanced')
      end

      expect { guard.passes? }.to raise_error(Servus::UndeclaredFailureError, /ledger.unbalanced/)
    end

    it 'takes codes only, not other guards' do
      guard = frozen_guard
      expect { Class.new(Servus::Guard) { failures guard } }.to raise_error(ArgumentError, /takes catalog codes;/)
    end
  end
end
