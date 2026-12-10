# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Manifest do
  before do
    stub_const('ManifestFrozenGuard', Class.new(Servus::Guard) do
      def verify = failure(:account_frozen)
    end)

    stub_const('Manifest::Transfer::Service', Class.new(Servus::Base) do
      schema arguments: { type: 'object', required: ['amount'], properties: { amount: { type: 'integer' } } }
      schema failure: { type: 'object', properties: { code: { enum: %w[account_frozen ledger.unavailable] } } }
      rescue_from ZeroDivisionError, use: :'ledger.unavailable'
      emits :manifest_transferred, on: :success
      emits :manifest_refused, on: :failure, if: ->(_result) { true }

      def initialize(amount:) = @amount = amount
      def call = success(amount: @amount)
    end)

    stub_const('ManifestTransferred', Class.new(Servus::Event) do
      event_name :manifest_transferred
      subject :amount
      schema payload: { type: 'object' }
    end)
  end

  after { Servus::Events::Bus.clear }

  let(:manifest) { Servus.manifest }
  let(:service) { manifest[:services].find { |entry| entry[:name] == 'Manifest::Transfer::Service' } }

  it 'describes a service: schemas, rescue_from and emits' do
    expect(service[:schemas][:arguments]['required']).to eq(['amount'])
    expect(service[:schemas][:failure].dig('properties', 'code', 'enum')).to eq(%w[account_frozen ledger.unavailable])
    expect(service[:rescue_from]).to eq([{ exceptions: ['ZeroDivisionError'], code: :'ledger.unavailable',
                                           handled_by: :code }])
    expect(service[:emits]).to contain_exactly(
      { event: :manifest_transferred, on: :success, conditional: false },
      { event: :manifest_refused, on: :failure, conditional: true }
    )
  end

  it 'leaves out anonymous classes' do
    Class.new(Servus::Base)

    expect(manifest[:services].map { |entry| entry[:name] }).to all(be_a(String))
  end

  it 'describes an event: its schema, subject and the services that emit it' do
    event = manifest[:events].find { |entry| entry[:name] == :manifest_transferred }

    expect(event).to include(class: 'ManifestTransferred', subject: :amount,
                             emitted_by: ['Manifest::Transfer::Service'], enqueues: [])
    expect(event[:schema]['type']).to eq('object')
  end

  it 'lists the guards by name' do
    expect(manifest[:guards]).to include({ name: 'ManifestFrozenGuard' })
  end

  it 'describes the catalog: every code with its kind and status, and the kinds' do
    code = manifest[:errors][:codes].find { |entry| entry[:code] == :'treasury.insufficient_funds' }

    expect(code).to include(kind: :unprocessable, status: 422, message: 'Only %{available} gold dragons available')
    expect(code[:data]['required']).to eq(['available'])
    expect(manifest[:errors][:kinds]).to include(legal_hold: 451)
  end

  it 'is plain data that turns into JSON' do
    expect { JSON.generate(manifest.as_json) }.not_to raise_error
  end
end
