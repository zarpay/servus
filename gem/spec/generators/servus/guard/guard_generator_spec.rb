# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'tmpdir'
require 'rails/generators'
require 'generators/servus/guard/guard_generator'

RSpec.describe Servus::Generators::GuardGenerator do
  let(:tmp_root) { Dir.mktmpdir('servus-generator-spec') }

  around do |example|
    original = Servus.config.tests_dir
    example.run
  ensure
    Servus.config.tests_dir = original
    FileUtils.rm_rf(tmp_root)
  end

  def invoke(name, *parameters)
    described_class.start([name, *parameters], destination_root: tmp_root)
  end

  it 'places the spec under spec/ by default' do
    invoke('eligible_transfer')

    expect(File).to exist(File.join(tmp_root, 'spec/guards/eligible_transfer_guard_spec.rb'))
  end

  context 'with config.tests_dir set' do
    before do
      Servus.config.tests_dir = 'test'

      invoke('eligible_transfer')
    end

    it 'places the spec under that directory' do
      expect(File).to exist(File.join(tmp_root, 'test/guards/eligible_transfer_guard_spec.rb'))
    end

    it 'places no spec under spec/' do
      expect(File).not_to exist(File.join(tmp_root, 'spec/guards/eligible_transfer_guard_spec.rb'))
    end
  end

  context 'with a namespaced name' do
    before { invoke('treasury/eligible_transfer') }

    it 'keeps the namespace in the path and nests the class in it' do
      content = File.read(File.join(tmp_root, 'app/guards/treasury/eligible_transfer_guard.rb'))
      expect(content).to include("module Treasury\n").and include('  class EligibleTransferGuard < Servus::Guard')
    end

    it 'keeps the namespace in the spec path' do
      expect(File).to exist(File.join(tmp_root, 'spec/guards/treasury/eligible_transfer_guard_spec.rb'))
    end
  end

  it 'does not repeat a suffix the name already has' do
    invoke('EligibleTransferGuard')

    expect(File).to exist(File.join(tmp_root, 'app/guards/eligible_transfer_guard.rb'))
  end

  describe 'the generated arguments schema' do
    subject(:contents) do
      invoke('treasury/sufficient_balance', 'account', 'amount:integer')
      File.read(File.join(tmp_root, 'app/guards/treasury/sufficient_balance_guard.rb'))
    end

    it 'is live code' do
      expect(contents).to match(/^\s{4}schema arguments: \{/)
    end

    it 'requires every declared parameter' do
      expect(contents).to include('required: %w[account amount]')
    end

    it 'uses the type in the property' do
      expect(contents).to include("amount: { type: 'integer' }")
    end

    it 'leaves an untyped parameter without a type' do
      expect(contents).to include('account: {}')
    end

    it 'writes no initialize' do
      expect(contents).not_to include('def initialize')
    end
  end

  it 'declares an empty arguments schema for a guard with no parameters' do
    invoke('eligible_transfer')

    contents = File.read(File.join(tmp_root, 'app/guards/eligible_transfer_guard.rb'))
    expect(contents).to include("required: [],\n    properties: {}")
  end

  it 'passes the parameters in the generated spec' do
    invoke('eligible_transfer', 'account')

    contents = File.read(File.join(tmp_root, 'spec/guards/eligible_transfer_guard_spec.rb'))
    expect(contents).to include('described_class.passes?(account: account)')
  end

  it 'produces a guard Servus can build from its arguments' do
    invoke('generated/open_gate', 'gate')

    load File.join(tmp_root, 'app/guards/generated/open_gate_guard.rb')

    expect(Generated::OpenGateGuard.passes?(gate: 'north')).to be(true)
  end
end
