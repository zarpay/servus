# frozen_string_literal: true

RSpec.describe Servus::Schema::Declaration, :schema_registry do
  let(:service_class) { stub_const('DeclarationTest::Service', Class.new(Servus::Base)) }

  describe '.schema' do
    it 'stores a declared schema with indifferent access' do
      service_class.schema arguments: { type: 'object', required: ['name'] }

      expect(service_class.schema_for(:arguments).values_at(:type, 'type')).to eq(%w[object object])
    end

    it 'leaves other kinds untouched' do
      service_class.schema arguments: { type: 'object' }

      expect(%i[result decline].map { |kind| service_class.schema_for(kind) }).to eq([nil, nil])
    end

    context 'when a later declaration names another kind' do
      before do
        service_class.schema arguments: { type: 'object' }
        service_class.schema result: { type: 'array' }
      end

      it 'preserves the earlier declaration of the omitted kind' do
        expect(service_class.schema_for(:arguments)['type']).to eq('object')
      end

      it 'stores the kind the later declaration names' do
        expect(service_class.schema_for(:result)['type']).to eq('array')
      end
    end

    it 'replaces an earlier declaration of the same kind' do
      service_class.schema arguments: { type: 'object' }
      service_class.schema arguments: { type: 'array' }

      expect(service_class.schema_for(:arguments)['type']).to eq('array')
    end

    # A nil here is almost always a lookup that failed. Accepting it would
    # leave the class validating nothing, with nothing to indicate that.
    it 'raises on an explicit nil rather than silently declaring nothing' do
      expect { service_class.schema arguments: nil }
        .to raise_error(ArgumentError, /declared a nil arguments schema/)
    end

    it 'raises on an unknown schema kind' do
      expect { service_class.schema argument: { type: 'object' } }
        .to raise_error(ArgumentError, /unknown schema kind :argument/)
    end

    it 'lists the valid kinds when rejecting an unknown one' do
      expect { service_class.schema payload: { type: 'object' } }
        .to raise_error(ArgumentError, /Valid: :arguments, :result, :decline/)
    end

    it 'reports every unknown kind at once' do
      expect { service_class.schema foo: {}, bar: {} }
        .to raise_error(ArgumentError, /unknown schema kinds :foo, :bar/)
    end
  end

  describe 'compiled readers' do
    before do
      Servus::Schema.register('core', { '$defs' => { 'amount' => { 'type' => 'integer' } } })
      service_class.schema arguments: {
        type: 'object',
        properties: { fee: { '$ref' => '#/core/$defs/amount' } }
      }
    end

    it 'resolves refs' do
      expect(service_class.schema_for(:arguments).dig('properties', 'fee')).to eq({ 'type' => 'integer' })
    end

    it 'memoizes the compiled result' do
      first = service_class.schema_for(:arguments)

      expect(service_class.schema_for(:arguments)).to equal(first)
    end

    it 'recompiles when a referenced fragment changes' do
      service_class.schema_for(:arguments)

      Servus::Schema.register('core', { '$defs' => { 'amount' => { 'type' => 'number' } } })

      expect(service_class.schema_for(:arguments).dig('properties', 'fee')).to eq({ 'type' => 'number' })
    end

    it 'recompiles when the schema is redeclared' do
      service_class.schema_for(:arguments)

      service_class.schema arguments: { type: 'array' }

      expect(service_class.schema_for(:arguments)['type']).to eq('array')
    end
  end

  describe 'inheritance' do
    let(:parent) do
      stub_const('DeclarationTest::Parent', Class.new(Servus::Base)).tap do |klass|
        klass.schema arguments: { type: 'object', required: ['name'] }
      end
    end

    let(:child) { stub_const('DeclarationTest::Child', Class.new(parent)) }

    # Without this a subclass silently validates nothing, which is the exact
    # failure this subsystem exists to prevent.
    it 'inherits a parent schema' do
      expect(child.schema_for(:arguments)['required']).to eq(['name'])
    end

    context 'when a child overrides the schema' do
      before { child.schema arguments: { type: 'object', required: ['email'] } }

      it "uses the child's schema for the child" do
        expect(child.schema_for(:arguments)['required']).to eq(['email'])
      end

      it 'leaves the parent schema unaffected' do
        expect(parent.schema_for(:arguments)['required']).to eq(['name'])
      end
    end

    it 'returns nil when no ancestor declares one' do
      expect(child.schema_for(:result)).to be_nil
    end
  end

  describe '.schema_for' do
    it 'returns nil when no schema is declared' do
      expect(service_class.schema_for(:arguments)).to be_nil
    end

    context 'when a schema is declared' do
      before { service_class.schema arguments: { type: 'object', required: ['name'] } }

      it 'returns the compiled schema for a symbol' do
        expect(service_class.schema_for(:arguments)['required']).to eq(['name'])
      end

      it 'returns the same compiled schema for a string' do
        expect(service_class.schema_for('arguments')).to equal(service_class.schema_for(:arguments))
      end
    end

    it 'raises rather than returning nothing when a $ref cannot be resolved' do
      service_class.schema arguments: { '$ref' => '#/nope/$defs/thing' }

      expect { service_class.schema_for(:arguments) }.to raise_error(Servus::Schema::UnknownKeyError)
    end

    it 'raises for a kind the class does not declare' do
      expect { service_class.schema_for(:payload) }
        .to raise_error(ArgumentError, /unknown schema type "payload". Valid: arguments, result, decline/)
    end
  end

  describe 'events' do
    let(:event_class) { stub_const('DeclarationTest::Event', Class.new(Servus::Event)) }

    it 'declares only a payload kind' do
      expect { event_class.schema arguments: { type: 'object' } }
        .to raise_error(ArgumentError, /Valid: :payload/)
    end

    it 'compiles the payload schema' do
      Servus::Schema.register('core', { '$defs' => { 'id' => { 'type' => 'integer' } } })
      event_class.schema payload: { properties: { id: { '$ref' => '#/core/$defs/id' } } }

      expect(event_class.schema_for(:payload).dig('properties', 'id')).to eq({ 'type' => 'integer' })
    end

    it 'raises on an explicit nil payload' do
      expect { event_class.schema payload: nil }
        .to raise_error(ArgumentError, /declared a nil payload schema/)
    end
  end
end
