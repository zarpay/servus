# frozen_string_literal: true

require 'spec_helper'

require 'active_record'

require 'spec_support/lazily_models'

RSpec.describe Servus::Support::Arguments do
  # A service whose call answers each of its arguments.
  let(:service_class) do
    stub_const(
      'ArgumentsTest::Deposit',
      Class.new(Servus::Base) do
        schema arguments: {
          type: 'object',
          required: %w[amount],
          properties: {
            amount: { type: 'integer' },
            memo: { type: 'string', default: '' },
            note: { type: 'string' }
          }
        }

        def call
          complete(
            amount: amount,
            memo: memo,
            note: note
          )
        end
      end
    )
  end

  # A service with one argument, whose properties the example gives.
  def service_with(properties)
    stub_const(
      'ArgumentsTest::Named',
      Class.new(Servus::Base) do
        schema arguments: {
          type: 'object',
          properties: properties
        }

        def call = complete({})
      end
    )
  end

  describe 'setting the arguments' do
    it 'sets an argument to the value passed' do
      expect(service_class.call(amount: 5).data.amount).to eq(5)
    end

    it "sets a missing argument to its property's default" do
      expect(service_class.call(amount: 5).data.memo).to eq('')
    end

    it 'sets a missing argument with no default to nil' do
      expect(service_class.call(amount: 5).data.note).to be_nil
    end

    it 'gives each instance its own copy of a default' do
      tagger = stub_const(
        'ArgumentsTest::Tagger',
        Class.new(Servus::Base) do
          schema arguments: {
            type: 'object',
            properties: {
              tags: { type: 'array', default: [] }
            }
          }

          def call
            tags << 'seen'
            complete(tags: tags)
          end
        end
      )
      tagger.call

      expect(tagger.call.data.tags).to eq(['seen'])
    end

    it 'gives a Hash default Symbol keys, as a caller would pass it' do
      options = stub_const(
        'ArgumentsTest::Options',
        Class.new(Servus::Base) do
          schema arguments: {
            type: 'object',
            properties: {
              options: { type: 'object', default: { 'march_to' => 'the Wall', 'stops' => [{ 'at' => 'Winterfell' }] } }
            }
          }

          def call = complete(same: options == { march_to: 'the Wall', stops: [{ at: 'Winterfell' }] })
        end
      )

      expect(options.call.data.same).to be(true)
    end
  end

  describe 'the readers' do
    it 'defines a private reader for each property' do
      service_class.call(amount: 5)

      expect(service_class.private_instance_methods(false)).to include(:amount, :memo, :note)
    end
  end

  describe 'refused arguments' do
    it 'raises ArgumentError naming an argument the schema does not list' do
      expect { service_class.call(amount: 5, colour: 'red') }
        .to raise_error(ArgumentError, /unknown keyword: :colour/)
    end

    it 'accepts no arguments when the class declares no arguments schema' do
      bare = stub_const(
        'ArgumentsTest::Bare',
        Class.new(Servus::Base) do
          def call = complete({})
        end
      )

      expect { bare.call(amount: 5) }.to raise_error(ArgumentError, /unknown keyword: :amount/)
    end
  end

  describe 'a handwritten initialize' do
    it 'raises InitializerDefinedError when the class defines one' do
      own = stub_const(
        'ArgumentsTest::OwnInitialize',
        Class.new(Servus::Base) do
          def initialize(amount:)
            super()
            @amount = amount
          end

          def call = complete({})
        end
      )

      expect { own.call(amount: 5) }.to raise_error(Servus::InitializerDefinedError, /OwnInitialize/)
    end

    it 'raises InitializerDefinedError when an included module defines one' do
      initializer = Module.new do
        def initialize(**)
          super()
        end
      end
      included = stub_const(
        'ArgumentsTest::IncludedInitialize',
        Class.new(Servus::Base) do
          include initializer

          def call = complete({})
        end
      )

      expect { included.call }.to raise_error(Servus::InitializerDefinedError, /IncludedInitialize/)
    end
  end

  describe 'property names' do
    it 'raises ArgumentError for a name that is not a valid Ruby name' do
      named = service_with('gold-dragons': { type: 'integer' })

      expect { named.call }.to raise_error(ArgumentError, /not a valid Ruby name/)
    end

    it 'raises ArgumentError for a name that would replace an Object method' do
      named = service_with(hash: { type: 'string' })

      expect { named.call }.to raise_error(ArgumentError, /would replace Object#hash/)
    end

    it 'raises ArgumentError for a name that would replace a method Servus defines' do
      named = service_with(decline: { type: 'string' })

      expect { named.call }.to raise_error(ArgumentError, /would replace Servus::.*#decline/)
    end
  end

  describe "the class's own method" do
    it 'wins over the reader' do
      doubler = stub_const(
        'ArgumentsTest::Doubler',
        Class.new(Servus::Base) do
          schema arguments: {
            type: 'object',
            properties: {
              amount: { type: 'integer' }
            }
          }

          def call = complete(amount: amount)

          private

          def amount = @amount * 2
        end
      )

      expect(doubler.call(amount: 4).data.amount).to eq(8)
    end
  end

  describe 'a subclass' do
    it "uses its parent's schema when it declares none of its own" do
      child = stub_const('ArgumentsTest::Child', Class.new(service_class))

      expect(child.call(amount: 7).data.amount).to eq(7)
    end
  end

  describe 'with lazily' do
    it 'still resolves the record through the reader' do
      finder = stub_const(
        'ArgumentsTest::Finder',
        Class.new(Servus::Base) do
          lazily :user, finds: FakeModel

          schema arguments: {
            type: 'object',
            required: %w[user],
            properties: {
              user: {}
            }
          }

          def call = complete(user: user)
        end
      )

      expect(finder.call(user: 42).data.user).to have_attributes(class: FakeModel, id: 42)
    end

    it "resolves the record through a parent's resolver in a subclass" do
      parent = stub_const(
        'ArgumentsTest::ParentFinder',
        Class.new(Servus::Base) do
          lazily :user, finds: FakeModel

          schema arguments: {
            type: 'object',
            required: %w[user],
            properties: {
              user: {}
            }
          }

          def call = complete(user: user)
        end
      )
      child = stub_const('ArgumentsTest::ChildFinder', Class.new(parent))

      expect(child.call(user: 42).data.user).to have_attributes(class: FakeModel, id: 42)
    end
  end
end
