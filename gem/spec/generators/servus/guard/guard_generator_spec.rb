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

  def invoke(name)
    described_class.start([name], destination_root: tmp_root)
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
end
