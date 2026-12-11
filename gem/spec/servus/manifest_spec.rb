# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Manifest do
  before do
    stub_const(
      'ManifestFrozenGuard',
      Class.new(Servus::Guard) do
        def verify = decline(:account_frozen)
      end
    )

    stub_const(
      'ManifestBalanceGuard',
      Class.new(Servus::Guard) do
        schema arguments: {
          type: 'object',
          required: %w[balance],
          properties: {
            balance: { type: 'integer' }
          }
        }

        def verify = nil
      end
    )

    stub_const(
      'Manifest::Transfer::Service',
      Class.new(Servus::Base) do
        schema arguments: { type: 'object', required: ['amount'], properties: { amount: { type: 'integer' } } }
        schema decline: { type: 'object', properties: { code: { enum: %w[account_frozen ledger.unavailable] } } }
        rescue_from ZeroDivisionError, use: :'ledger.unavailable'
        emits :manifest_transferred, on: :complete
        emits :manifest_refused, on: :decline, if: ->(_result) { true }

        def call = complete(amount: amount)
      end
    )

    stub_const(
      'ManifestTransferred',
      Class.new(Servus::Event) do
        event_name :manifest_transferred
        schema payload: { type: 'object' }
      end
    )
  end

  after { Servus::Events::Bus.clear }

  let(:manifest) { Servus.manifest }
  let(:service) { manifest[:services].find { |entry| entry[:name] == 'Manifest::Transfer::Service' } }

  describe 'a service' do
    it 'describes its arguments schema' do
      expect(service[:schemas][:arguments]['required']).to eq(['amount'])
    end

    it 'describes its decline schema' do
      expect(service[:schemas][:decline].dig('properties', 'code', 'enum')).to eq(%w[account_frozen ledger.unavailable])
    end

    it 'describes its rescue_from' do
      expect(service[:rescue_from]).to eq(
        [
          {
            exceptions: ['ZeroDivisionError'],
            code: :'ledger.unavailable',
            handled_by: :code
          }
        ]
      )
    end

    it 'describes the events it emits' do
      expect(service[:emits]).to contain_exactly(
        { event: :manifest_transferred, on: :complete, conditional: false },
        { event: :manifest_refused, on: :decline, conditional: true }
      )
    end
  end

  it 'leaves out anonymous classes' do
    Class.new(Servus::Base)

    expect(manifest[:services].map { |entry| entry[:name] }).to all(be_a(String))
  end

  it 'describes an event: its schema and the services that emit it' do
    event = manifest[:events].find { |entry| entry[:name] == :manifest_transferred }

    expect(event).to include(
      class: 'ManifestTransferred',
      emitted_by: ['Manifest::Transfer::Service'],
      enqueues: [],
      schema: include('type' => 'object')
    )
  end

  it 'lists the guards by name' do
    expect(manifest[:guards]).to include({ name: 'ManifestFrozenGuard', schemas: {} })
  end

  it "describes a guard's arguments schema" do
    guard = manifest[:guards].find { |entry| entry[:name] == 'ManifestBalanceGuard' }

    expect(guard[:schemas][:arguments]['required']).to eq(['balance'])
  end

  it 'describes each catalog code with its kind, status, message and data schema' do
    code = manifest[:codes][:codes].find { |entry| entry[:code] == :'treasury.insufficient_funds' }

    expect(code).to include(
      kind: :unprocessable,
      status: 422,
      message: 'Only %{available} gold dragons available',
      data: include('required' => ['available'])
    )
  end

  it 'describes the catalog kinds with their statuses' do
    expect(manifest[:codes][:kinds]).to include(legal_hold: 451)
  end

  describe '#find' do
    let(:finder) { described_class.new }

    it 'finds a service by class name' do
      expect(finder.find('Manifest::Transfer::Service')).to include(name: 'Manifest::Transfer::Service')
    end

    it 'finds an event by its class name' do
      expect(finder.find('ManifestTransferred')).to include(name: :manifest_transferred)
    end

    it 'finds an event by its event name' do
      expect(finder.find('manifest_transferred')).to include(name: :manifest_transferred)
    end

    it 'finds a guard by class name' do
      expect(finder.find('ManifestFrozenGuard')).to eq({ name: 'ManifestFrozenGuard', schemas: {} })
    end

    it 'finds a catalog code by name' do
      expect(finder.find('treasury.insufficient_funds')).to include(code: :'treasury.insufficient_funds')
    end

    it 'returns nil for a name it does not know' do
      expect(described_class.new.find('Nope')).to be_nil
    end
  end

  it 'is plain data that turns into JSON' do
    expect { JSON.generate(manifest.as_json) }.not_to raise_error
  end
end
