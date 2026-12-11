# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Schema::Validator, :schema_registry do
  # A fresh class per example. Schemas live on the class, so sharing one across
  # examples lets a schema declared in one leak into the next.
  let(:service_class) do
    stub_const(
      'SchemaValidationTest::Service',
      Class.new(Servus::Base) do
        # Each example declares the schemas it needs, including the
        # arguments schema that gives this service its name and age.
        def call
          complete({ id: 123, name: name, age: age })
        end
      end
    )
  end

  describe '.validate_arguments!' do
    before do
      service_class.schema arguments: {
        type: 'object',
        required: ['name'],
        properties: {
          name: { type: 'string' },
          age: { type: 'integer', minimum: 18 }
        }
      }
    end

    it 'returns true for valid arguments' do
      expect(described_class.validate_arguments!(service_class, { name: 'John', age: 25 })).to be(true)
    end

    it 'returns true when no schema is declared' do
      expect(described_class.validate_arguments!(stub_const('Bare::Service', Class.new(Servus::Base)), {}))
        .to be(true)
    end

    it 'raises for a missing required field' do
      expect { described_class.validate_arguments!(service_class, { age: 25 }) }
        .to raise_error(Servus::ValidationError, /missing required properties: name/)
    end

    it 'raises for an invalid field type' do
      expect { described_class.validate_arguments!(service_class, { name: 'John', age: 'twenty' }) }
        .to raise_error(Servus::ValidationError, /is not an integer/)
    end

    it 'raises for an out of range value' do
      expect { described_class.validate_arguments!(service_class, { name: 'John', age: 17 }) }
        .to raise_error(Servus::ValidationError, /is less than: 18/)
    end

    it 'names the service in the error' do
      expect { described_class.validate_arguments!(service_class, {}) }
        .to raise_error(Servus::ValidationError, /Invalid arguments for SchemaValidationTest::Service/)
    end
  end

  describe '.validate_result!' do
    let(:completed_result) { Servus::Response.new(data: { id: 123 }) }
    let(:declined_result) { Servus::Response.new(reason: Servus::Codes.build(:'records.invalid')) }

    before do
      service_class.schema result: {
        type: 'object',
        required: %w[id status],
        properties: { id: { type: 'integer' }, status: { type: 'string' } }
      }
    end

    it 'returns a valid completed result unchanged' do
      valid = Servus::Response.new(data: { id: 123, status: 'complete' })

      expect(described_class.validate_result!(service_class, valid)).to eq(valid)
    end

    it 'returns declined results without validating them' do
      expect(described_class.validate_result!(service_class, declined_result)).to eq(declined_result)
    end

    it 'raises when a completed result is missing a required property' do
      expect { described_class.validate_result!(service_class, completed_result) }
        .to raise_error(Servus::ValidationError, /missing required properties: status/)
    end

    it 'raises when a completed result has the wrong type' do
      invalid = Servus::Response.new(data: { id: '123', status: 'complete' })

      expect { described_class.validate_result!(service_class, invalid) }
        .to raise_error(Servus::ValidationError, /is not an integer/)
    end
  end

  describe '.validate_result! with a decline schema' do
    def declined(data)
      Servus::Response.new(reason: Servus::Codes.build(:'records.invalid', message: 'invalid', data: data))
    end

    before do
      service_class.schema decline: {
        type: 'object',
        properties: {
          code: { enum: %w[records.invalid] },
          data: { type: %w[object null], properties: { reason: { type: 'string' } } }
        }
      }
    end

    it 'validates the whole reason against the decline schema' do
      valid = declined({ reason: 'invalid' })

      expect(described_class.validate_result!(service_class, valid)).to eq(valid)
    end

    it 'raises when the data does not match' do
      expect { described_class.validate_result!(service_class, declined({ reason: 123 })) }
        .to raise_error(Servus::InvalidResultError, /Invalid decline records.invalid from/)
    end

    it 'raises for a code the schema does not list' do
      other = Servus::Response.new(reason: Servus::Codes.build(:account_frozen))

      expect { described_class.validate_result!(service_class, other) }
        .to raise_error(Servus::InvalidResultError, %r{Invalid decline account_frozen from .*`/code` is not one of})
    end

    it 'checks declines that carry no data too' do
      no_data = declined(nil)

      expect(described_class.validate_result!(service_class, no_data)).to eq(no_data)
    end
  end

  describe ".validate_result! with a catalog entry's data schema" do
    def declined(data)
      Servus::Response.new(reason: Servus::Codes.build(:'treasury.insufficient_funds', data: data))
    end

    it 'accepts data the entry allows' do
      valid = declined({ available: 10 })

      expect(described_class.validate_result!(service_class, valid)).to eq(valid)
    end

    it 'raises when the data does not match, naming the code and the service' do
      expect { described_class.validate_result!(service_class, declined({ available: 'ten' })) }
        .to raise_error(
          Servus::InvalidResultError,
          /Invalid data for decline treasury.insufficient_funds from SchemaValidationTest::Service/
        )
    end

    it 'raises when the entry requires data and the decline carries none' do
      expect { described_class.validate_result!(service_class, declined(nil)) }
        .to raise_error(Servus::InvalidResultError, /Invalid data for decline treasury.insufficient_funds/)
    end
  end

  describe 'integration with .call' do
    before do
      service_class.schema(
        arguments: {
          type: 'object',
          required: %w[name age],
          properties: { name: { type: 'string' }, age: { type: 'integer', minimum: 18 } }
        },
        result: {
          type: 'object',
          required: %w[id name age],
          properties: { id: { type: 'integer' }, name: { type: 'string' }, age: { type: 'integer' } }
        }
      )
    end

    it 'validates arguments before the call and the result after it' do
      result = service_class.call(name: 'John', age: 25)

      expect(result).to be_completed.and(have_attributes(data: have_attributes(id: 123)))
    end

    it 'raises before the call for invalid arguments' do
      expect { service_class.call(name: 'John', age: 17) }
        .to raise_error(Servus::ValidationError, /is less than: 18/)
    end
  end

  describe 'schema enforcement' do
    after do
      Servus.config.require_service_result_schema = false
    end

    describe 'require_service_result_schema' do
      let(:completed_result) { Servus::Response.new(data: { id: 123 }) }
      let(:declined_result) { Servus::Response.new(reason: Servus::Codes.build(:'records.invalid')) }

      it 'raises when enabled and a completed result has no schema' do
        Servus.config.require_service_result_schema = true

        expect { described_class.validate_result!(service_class, completed_result) }
          .to raise_error(Servus::SchemaRequiredError, /require_service_result_schema/)
      end

      it 'does not raise for declined responses even when enabled' do
        Servus.config.require_service_result_schema = true

        expect(described_class.validate_result!(service_class, declined_result)).to eq(declined_result)
      end

      it 'does not raise when disabled' do
        Servus.config.require_service_result_schema = false

        expect(described_class.validate_result!(service_class, completed_result)).to eq(completed_result)
      end

      it 'does not raise when enabled and a result schema is declared' do
        Servus.config.require_service_result_schema = true
        service_class.schema result: { type: 'object', properties: { id: { type: 'integer' } } }

        expect(described_class.validate_result!(service_class, completed_result)).to eq(completed_result)
      end
    end
  end

  describe 'how schemas are read' do
    def validate(properties, args)
      service_class.schema arguments: { type: 'object', properties: properties }
      described_class.validate_arguments!(service_class, args)
    end

    let(:digits) { { code: { type: 'string', pattern: '^[0-9]+$' } } }

    it 'refuses a value whose second line misses the pattern' do
      expect { validate(digits, { code: "123\nDROP" }) }
        .to raise_error(Servus::ValidationError, /does not match pattern/)
    end

    it 'accepts a value the pattern matches whole' do
      expect(validate(digits, { code: '123' })).to be(true)
    end

    it 'reads items given as a list as draft-07 does, one schema per position' do
      expect { validate({ pair: { type: 'array', items: [{ type: 'integer' }] } }, { pair: ['one'] }) }
        .to raise_error(Servus::ValidationError, /integer/)
    end

    it 'leaves the email format unchecked' do
      expect(validate({ contact: { type: 'string', format: 'email' } }, { contact: 'not an address' })).to be(true)
    end

    it 'reads symbols in the schema as strings' do
      service_class.schema arguments: { type: 'object', required: %i[code], properties: { code: { enum: %i[gold] } } }

      expect(described_class.validate_arguments!(service_class, { code: 'gold' })).to be(true)
    end

    it 'accepts a relative uri' do
      expect(validate({ link: { type: 'string', format: 'uri' } }, { link: '/path' })).to be(true)
    end

    it 'refuses a uri that does not parse' do
      expect { validate({ link: { type: 'string', format: 'uri' } }, { link: 'http://a b' }) }
        .to raise_error(Servus::ValidationError, /format: uri/)
    end

    it 'checks the date-time format' do
      expect { validate({ at: { type: 'string', format: 'date-time' } }, { at: 'yesterday' }) }
        .to raise_error(Servus::ValidationError, /format: date-time/)
    end

    # Schemas are read as draft-07. What draft-07 added over draft-06 that
    # could refuse a value draft-06 accepted is left unchecked.
    context 'with if and then' do
      before do
        schema = { kind: { type: 'string' }, reason: { type: 'string' } }
        service_class.schema arguments: {
          type: 'object',
          properties: schema,
          if: { properties: { kind: { const: 'refund' } } },
          then: { required: %w[reason] }
        }
      end

      it 'applies then when if matches' do
        expect { described_class.validate_arguments!(service_class, { kind: 'refund' }) }
          .to raise_error(Servus::ValidationError, /reason/)
      end

      it 'skips then when if does not match' do
        expect(described_class.validate_arguments!(service_class, { kind: 'sale' })).to be(true)
      end
    end

    it 'leaves the formats draft-07 added unchecked' do
      expect(validate({ on: { type: 'string', format: 'date' } }, { on: 'someday' })).to be(true)
    end

    it 'keeps contentEncoding base64 and contentMediaType as annotations' do
      blob = { type: 'string', contentEncoding: 'base64', contentMediaType: 'application/json' }

      expect(validate({ blob: blob }, { blob: 'not base64 !!' })).to be(true)
    end

    it 'keeps another contentEncoding as an annotation' do
      expect(validate({ blob: { type: 'string', contentEncoding: 'quoted-printable' } }, { blob: 'x' })).to be(true)
    end
  end
end
