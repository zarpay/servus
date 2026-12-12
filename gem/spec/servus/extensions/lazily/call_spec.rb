# frozen_string_literal: true

require 'spec_helper'

require 'active_record'

require 'spec_support/lazily_models'

RSpec.describe Servus::Extensions::Lazily::Call do
  # Matches an instance of klass whose readers return the given values.
  def a_record(klass, **attributes)
    a_kind_of(klass).and(an_object_having_attributes(**attributes))
  end

  describe 'DSL registration' do
    it 'stores resolver config in lazy_resolvers' do
      service_class = Class.new(Servus::Base) do
        lazily :user, finds: FakeModel
      end

      expect(service_class.lazy_resolvers[:user]).to eq({ klass: FakeModel, by: :id, optional: false })
    end

    it 'stores optional: true when given' do
      service_class = Class.new(Servus::Base) do
        lazily :user, finds: FakeModel, optional: true
      end

      expect(service_class.lazy_resolvers[:user]).to eq({ klass: FakeModel, by: :id, optional: true })
    end

    it 'accumulates multiple lazily declarations' do
      service_class = Class.new(Servus::Base) do
        lazily :user, finds: FakeModel
        lazily :account, finds: FakeAccount, by: :uuid
      end

      expect(service_class.lazy_resolvers.keys).to eq(%i[user account])
    end

    it 'includes the resolvers a subclass inherits' do
      parent = Class.new(Servus::Base) do
        lazily :user, finds: FakeModel
      end
      child = Class.new(parent) do
        lazily :account, finds: FakeAccount, by: :uuid
      end

      expect(child.lazy_resolvers.keys).to eq(%i[user account])
    end

    it 'returns empty hash when none defined' do
      service_class = Class.new(Servus::Base)
      expect(service_class.lazy_resolvers).to eq({})
    end
  end

  describe 'resolution with ID (default .find)' do
    let(:service_class) do
      Class.new(Servus::Base) do
        lazily :user, finds: FakeModel

        schema arguments: {
          type: 'object',
          required: %w[user],
          properties: {
            user: {}
          }
        }

        def call
          complete(user: user)
        end
      end
    end

    it 'resolves an integer ID to a record via .find' do
      expect(service_class.send(:new, user: 42).user).to a_record(FakeModel, id: 42)
    end

    it 'resolves a string ID to a record via .find' do
      expect(service_class.send(:new, user: '42').user).to a_record(FakeModel, id: '42')
    end

    it 'calls .find only once across repeated reads' do
      expect(FakeModel).to receive(:find).with(42).once.and_call_original

      instance = service_class.send(:new, user: 42)
      2.times { instance.user }
    end

    it 'returns the same record on repeated reads' do
      instance   = service_class.send(:new, user: 42)
      first_call = instance.user

      expect(instance.user).to equal(first_call)
    end

    it 'writes resolved record back to the ivar' do
      instance = service_class.send(:new, user: 42)
      instance.user

      expect(instance.instance_variable_get(:@user)).to a_record(FakeModel, id: 42)
    end
  end

  describe 'resolution with instance (skip query)' do
    let(:service_class) do
      Class.new(Servus::Base) do
        lazily :user, finds: FakeModel

        schema arguments: {
          type: 'object',
          required: %w[user],
          properties: {
            user: {}
          }
        }

        def call
          complete(user: user)
        end
      end
    end

    it 'returns instance directly when value is_a? target class' do
      existing_user = FakeModel.new(id: 7, email: 'alice@example.com')
      instance      = service_class.send(:new, user: existing_user)

      expect(instance.user).to equal(existing_user)
    end

    it 'does not call .find when value is already an instance' do
      existing_user = FakeModel.new(id: 7)

      expect(FakeModel).not_to receive(:find)

      instance = service_class.send(:new, user: existing_user)
      instance.user
    end
  end

  describe 'resolution with custom column (by:)' do
    let(:service_class) do
      Class.new(Servus::Base) do
        lazily :account, finds: FakeAccount, by: :uuid

        schema arguments: {
          type: 'object',
          required: %w[account],
          properties: {
            account: {}
          }
        }

        def call
          complete(account: account)
        end
      end
    end

    it 'resolves via .find_by! with a string value' do
      instance = service_class.send(:new, account: 'abc-def-123')

      expect(instance.account).to a_record(FakeAccount, uuid: 'abc-def-123')
    end

    it 'resolves via .find_by! with an integer value' do
      instance = service_class.send(:new, account: 42)
      resolved = instance.account

      expect(resolved).to be_a(FakeAccount)
    end

    it 'raises when .find_by! raises (record not found)' do
      instance = service_class.send(:new, account: 'missing')

      expect { instance.account }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe 'nil handling' do
    let(:service_class) do
      Class.new(Servus::Base) do
        lazily :user, finds: FakeModel

        schema arguments: {
          type: 'object',
          required: %w[user],
          properties: {
            user: {}
          }
        }

        def call
          complete(user: user)
        end
      end
    end

    it 'raises NotFoundError with descriptive message' do
      instance = service_class.send(:new, user: nil)

      expect { instance.user }.to raise_error(
        Servus::Extensions::Lazily::Errors::NotFoundError,
        /Couldn't find FakeModel/
      )
    end

    it 'includes the param name in the error message' do
      instance = service_class.send(:new, user: nil)

      expect { instance.user }.to raise_error(
        Servus::Extensions::Lazily::Errors::NotFoundError,
        /user was nil/
      )
    end
  end

  describe 'array input' do
    let(:service_class) do
      Class.new(Servus::Base) do
        lazily :users, finds: FakeModel

        schema arguments: {
          type: 'object',
          required: %w[users],
          properties: {
            users: {}
          }
        }

        def call
          complete(users: users)
        end
      end
    end

    it 'resolves array of IDs via .where' do
      instance = service_class.send(:new, users: [1, 2, 3])

      expect(instance.users).to match(
        [
          a_record(FakeModel, id: 1),
          a_record(FakeModel, id: 2),
          a_record(FakeModel, id: 3)
        ]
      )
    end

    it 'resolves array with custom column via .where' do
      svc = Class.new(Servus::Base) do
        lazily :accounts, finds: FakeAccount, by: :uuid

        schema arguments: {
          type: 'object',
          required: %w[accounts],
          properties: {
            accounts: {}
          }
        }

        def call
          complete(accounts: accounts)
        end
      end

      instance = svc.send(:new, accounts: %w[uuid-1 uuid-2])

      expect(instance.accounts).to match(
        [
          a_record(FakeAccount, uuid: 'uuid-1'),
          a_record(FakeAccount, uuid: 'uuid-2')
        ]
      )
    end

    it 'returns an empty array for an empty array (no raise)' do
      instance = service_class.send(:new, users: [])

      expect(instance.users).to eq([])
    end

    it 'calls .where only once across repeated reads' do
      expect(FakeModel).to receive(:where).once.and_call_original

      instance = service_class.send(:new, users: [1, 2])
      2.times { instance.users }
    end

    it 'returns the same array on repeated reads' do
      instance   = service_class.send(:new, users: [1, 2])
      first_call = instance.users

      expect(instance.users).to equal(first_call)
    end
  end

  describe 'multiple resolvers on same service' do
    let(:service_class) do
      Class.new(Servus::Base) do
        lazily :user, finds: FakeModel
        lazily :account, finds: FakeAccount, by: :uuid

        schema arguments: {
          type: 'object',
          required: %w[user account],
          properties: {
            user: {},
            account: {}
          }
        }

        def call
          complete(user: user, account: account)
        end
      end
    end

    let(:instance) { service_class.send(:new, user: 1, account: 'abc-123') }

    it 'resolves the user by id' do
      expect(instance.user).to a_record(FakeModel, id: 1)
    end

    it 'resolves the account by uuid' do
      expect(instance.account).to a_record(FakeAccount, uuid: 'abc-123')
    end

    it 'memoizes the user separately from the account' do
      user = instance.user
      instance.account

      expect(instance.user).to equal(user)
    end

    it 'memoizes the account separately from the user' do
      account = instance.account
      instance.user

      expect(instance.account).to equal(account)
    end
  end

  describe 'the reader Servus defines from the schema' do
    it 'does not replace the lazily reader' do
      service_class = Class.new(Servus::Base) do
        lazily :user, finds: FakeModel

        schema arguments: {
          type: 'object',
          required: %w[user],
          properties: {
            user: {}
          }
        }

        def call
          complete(user: user)
        end
      end

      expect(service_class.call(user: 42).data.user).to a_record(FakeModel, id: 42)
    end
  end

  describe 'integration with service .call' do
    module LazilyTest
      class PaymentService < Servus::Base
        lazily :user, finds: FakeModel

        schema arguments: {
          type: 'object',
          required: %w[user amount],
          properties: {
            user: {},
            amount: {}
          }
        }

        def call
          complete(user: user, charged: amount)
        end
      end
    end

    it 'resolves lazily during call with an ID' do
      result = LazilyTest::PaymentService.call(user: 42, amount: 100)

      expect(result).to be_completed.and have_attributes(
        data: an_object_having_attributes(user: a_record(FakeModel, id: 42))
      )
    end

    it 'passes through an already-loaded instance' do
      existing = FakeModel.new(id: 7, email: 'test@example.com')
      result   = LazilyTest::PaymentService.call(user: existing, amount: 100)

      expect(result).to be_completed.and have_attributes(
        data: an_object_having_attributes(user: equal(existing))
      )
    end
  end

  describe 'edge cases' do
    it 'does not resolve if the accessor is never called' do
      service_class = Class.new(Servus::Base) do
        lazily :user, finds: FakeModel

        schema arguments: {
          type: 'object',
          required: %w[user],
          properties: {
            user: {}
          }
        }

        def call
          complete(skipped: true)
        end
      end

      expect(FakeModel).not_to receive(:find)
      service_class.send(:new, user: 42).send(:call)
    end

    it 'raises ActiveRecord::RecordNotFound when .find fails' do
      service_class = Class.new(Servus::Base) do
        lazily :user, finds: FakeModel

        schema arguments: {
          type: 'object',
          required: %w[user],
          properties: {
            user: {}
          }
        }

        def call
          complete(user: user)
        end
      end

      instance = service_class.send(:new, user: 999)
      expect { instance.user }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe 'optional:' do
    def build_service(name, optional:, finds: FakeModel, by: :id)
      Class.new(Servus::Base) do
        lazily name, finds: finds, by: by, optional: optional

        # An input that isn't passed is nil, as it has no default.
        schema arguments: {
          type: 'object',
          properties: {
            name => {}
          }
        }

        define_method(:call) { complete(name => public_send(name)) }
      end
    end

    context 'with optional: true' do
      let(:service_class) { build_service(:user, optional: true) }

      it 'resolves nil to nil' do
        expect(service_class.send(:new, user: nil).user).to be_nil
      end

      it 'resolves an input that is not passed to nil' do
        expect(service_class.send(:new).user).to be_nil
      end

      it 'resolves an id that finds no record to nil' do
        expect(service_class.send(:new, user: 999).user).to be_nil
      end

      it 'resolves a by: value that finds no record to nil' do
        svc = build_service(:account, optional: true, finds: FakeAccount, by: :uuid)

        expect(svc.send(:new, account: 'missing').account).to be_nil
      end

      it 'resolves an id that finds a record' do
        expect(service_class.send(:new, user: 42).user).to a_record(FakeModel, id: 42)
      end

      it 'resolves a by: value that finds a record' do
        svc = build_service(:account, optional: true, finds: FakeAccount, by: :uuid)

        expect(svc.send(:new, account: 'abc-123').account).to a_record(FakeAccount, uuid: 'abc-123')
      end

      it 'does not query for a record of the right class' do
        existing = FakeModel.new(id: 7)
        expect(FakeModel).not_to receive(:find_by)

        service_class.send(:new, user: existing).user
      end

      it 'returns a record of the right class unchanged' do
        existing = FakeModel.new(id: 7)

        expect(service_class.send(:new, user: existing).user).to equal(existing)
      end

      it 'returns only the records found for an array of ids' do
        svc = build_service(:users, optional: true)

        expect(svc.send(:new, users: [1, 999, 3]).users.map(&:id)).to eq([1, 3])
      end

      it 'returns an empty array when no ids in the array find a record' do
        svc = build_service(:users, optional: true)

        expect(svc.send(:new, users: [999]).users).to eq([])
      end

      it 'queries only once for a record that is not found' do
        expect(FakeModel).to receive(:find_by).once.and_call_original

        instance = service_class.send(:new, user: 999)
        2.times { instance.user }
      end

      it 'keeps returning nil after a record is not found' do
        instance = service_class.send(:new, user: 999)
        instance.user

        expect(instance.user).to be_nil
      end

      it 'returns a completed result with nil through .call' do
        result = service_class.call(user: nil)

        expect(result).to be_completed.and have_attributes(
          data: an_object_having_attributes(user: nil)
        )
      end
    end

    context 'with optional: false (default)' do
      let(:service_class) { build_service(:user, optional: false) }

      it 'raises NotFoundError for nil' do
        expect { service_class.send(:new, user: nil).user }.to raise_error(
          Servus::Extensions::Lazily::Errors::NotFoundError, /user was nil/
        )
      end

      it 'raises NotFoundError for an input that is not passed' do
        expect { service_class.send(:new).user }.to raise_error(
          Servus::Extensions::Lazily::Errors::NotFoundError, /user was nil/
        )
      end

      it 'raises ActiveRecord::RecordNotFound for an id that finds no record' do
        expect { service_class.send(:new, user: 999).user }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'raises ActiveRecord::RecordNotFound for a by: value that finds no record' do
        svc = build_service(:account, optional: false, finds: FakeAccount, by: :uuid)

        expect { svc.send(:new, account: 'missing').account }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it 'returns a record of the right class unchanged' do
        existing = FakeModel.new(id: 7)

        expect(service_class.send(:new, user: existing).user).to equal(existing)
      end

      it 'returns only the records .where finds for an array of ids, as before' do
        svc = build_service(:users, optional: false)

        expect(svc.send(:new, users: [1, 999, 3]).users.map(&:id)).to eq([1, 3])
      end
    end
  end
end
