# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'tmpdir'
require 'rails/generators'
require 'generators/servus/service/service_generator'

RSpec.describe Servus::Generators::ServiceGenerator do
  let(:tmp_root) { Dir.mktmpdir('servus-generator-spec') }

  around do |example|
    original_tests    = Servus.config.tests_dir
    original_services = Servus.config.services_dir
    example.run
  ensure
    Servus.config.tests_dir    = original_tests
    Servus.config.services_dir = original_services
    FileUtils.rm_rf(tmp_root)
  end

  def invoke(name, *parameters)
    described_class.start([name, *parameters], destination_root: tmp_root)
  end

  it 'places the spec under spec/ by default' do
    invoke('treasury/transfer_gold', 'from_account')

    expect(File).to exist(File.join(tmp_root, 'spec/services/treasury/transfer_gold/service_spec.rb'))
  end

  context 'with config.tests_dir set' do
    before do
      Servus.config.tests_dir = 'test'

      invoke('treasury/transfer_gold', 'from_account')
    end

    it 'places the spec under the configured directory' do
      expect(File).to exist(File.join(tmp_root, 'test/services/treasury/transfer_gold/service_spec.rb'))
    end

    it 'does not place the spec under spec/' do
      expect(File).not_to exist(File.join(tmp_root, 'spec/services/treasury/transfer_gold/service_spec.rb'))
    end
  end

  it 'generates the service class' do
    invoke('treasury/transfer_gold', 'from_account')

    expect(File).to exist(File.join(tmp_root, 'app/services/treasury/transfer_gold/service.rb'))
  end

  context 'with config.services_dir set' do
    before do
      Servus.config.services_dir = 'app/domain'

      invoke('treasury/transfer_gold', 'from_account')
    end

    it 'places the service under the configured directory' do
      expect(File).to exist(File.join(tmp_root, 'app/domain/treasury/transfer_gold/service.rb'))
    end

    it 'does not place the service under app/services' do
      expect(File).not_to exist(File.join(tmp_root, 'app/services/treasury/transfer_gold/service.rb'))
    end
  end

  describe 'the generated schema declaration' do
    subject(:contents) do
      invoke('treasury/transfer_gold', 'from_account', 'gold_dragons')
      File.read(File.join(tmp_root, 'app/services/treasury/transfer_gold/service.rb'))
    end

    # Commented-out scaffolding gets skipped. Real code gets filled in.
    it 'is live code rather than a comment block' do
      expect(contents).to match(/^\s{6}schema\(/)
    end

    it 'declares both an arguments and a result schema' do
      expect(contents).to include('arguments: {', 'result: {')
    end

    it 'requires every declared parameter' do
      expect(contents).to include('required: %w[from_account gold_dragons]')
    end

    it 'lists every parameter as a property' do
      expect(contents).to include('from_account: {', 'gold_dragons: {')
    end

    it 'still generates a schema when docs are skipped' do
      described_class.start(
        ['treasury/transfer_gold', 'from_account', '--no-docs'],
        destination_root: tmp_root
      )
      written = File.read(File.join(tmp_root, 'app/services/treasury/transfer_gold/service.rb'))

      expect(written).to match(/^\s{6}schema\(/)
    end

    it 'produces a service whose schema Servus accepts' do
      invoke('generated/transfer_gold', 'from_account')

      load File.join(tmp_root, 'app/services/generated/transfer_gold/service.rb')

      expect(Generated::TransferGold::Service.schema_for(:arguments)['required']).to eq(['from_account'])
    end

    it 'produces a service Servus can build from its arguments' do
      invoke('generated/pay_toll', 'from_account')

      load File.join(tmp_root, 'app/services/generated/pay_toll/service.rb')

      expect(Generated::PayToll::Service.call(from_account: 'crown')).to be_completed
    end
  end

  describe 'the arguments' do
    subject(:contents) do
      invoke('treasury/transfer_gold', 'from_account', 'gold_dragons')
      File.read(File.join(tmp_root, 'app/services/treasury/transfer_gold/service.rb'))
    end

    it 'are declared only by the schema, with no initialize' do
      expect(contents).not_to include('def initialize')
    end

    it 'get no attr_reader, as Servus defines the readers' do
      expect(contents).not_to include('attr_reader')
    end
  end

  describe 'a service generated with no parameters' do
    subject(:contents) do
      invoke('treasury/reconcile')
      File.read(File.join(tmp_root, 'app/services/treasury/reconcile/service.rb'))
    end

    it 'declares an empty required list rather than omitting it' do
      expect(contents).to include('required: []')
    end
  end

  it 'nests the service in a module for each part of its name' do
    invoke('treasury/transfer_gold')

    contents = File.read(File.join(tmp_root, 'app/services/treasury/transfer_gold/service.rb'))
    expect(contents).to include("module Treasury\n  module TransferGold\n")
  end

  it 'mirrors a custom services_dir in the spec path' do
    Servus.config.services_dir = 'app/domain'

    invoke('treasury/transfer_gold')

    expect(File).to exist(File.join(tmp_root, 'spec/domain/treasury/transfer_gold/service_spec.rb'))
  end

  context 'with typed parameters' do
    let(:contents) do
      invoke('treasury/transfer_gold', 'from_account', 'gold_dragons:integer')
      File.read(File.join(tmp_root, 'app/services/treasury/transfer_gold/service.rb'))
    end

    it 'uses the type in the arguments schema' do
      expect(contents).to include("gold_dragons: { type: 'integer' }")
    end

    it 'leaves an untyped parameter without a type' do
      expect(contents).to include('from_account: {}')
    end

    it 'names the argument in example calls without the type' do
      expect(contents).to include('.call(from_account: value, gold_dragons: value)')
    end
  end
end
