# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'tmpdir'
require 'rails/generators'
require 'generators/servus/event/event_generator'

RSpec.describe Servus::Generators::EventGenerator do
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

  it 'generates the event class with _event suffix' do
    invoke('gold_transferred')

    expect(File).to exist(File.join(tmp_root, 'app/events/gold_transferred_event.rb'))
  end

  it 'places the spec under spec/ by default' do
    invoke('gold_transferred')

    expect(File).to exist(File.join(tmp_root, 'spec/events/gold_transferred_event_spec.rb'))
  end

  context 'with config.tests_dir set' do
    before do
      Servus.config.tests_dir = 'test'

      invoke('gold_transferred')
    end

    it 'places the spec under that directory' do
      expect(File).to exist(File.join(tmp_root, 'test/events/gold_transferred_event_spec.rb'))
    end

    it 'places no spec under spec/' do
      expect(File).not_to exist(File.join(tmp_root, 'spec/events/gold_transferred_event_spec.rb'))
    end
  end

  it 'generates a class inheriting from Servus::Event' do
    invoke('gold_transferred')

    content = File.read(File.join(tmp_root, 'app/events/gold_transferred_event.rb'))
    expect(content).to include('class GoldTransferredEvent < Servus::Event')
  end

  context 'with a namespaced name' do
    before { invoke('treasury/gold_transferred') }

    it 'keeps the namespace in the path and nests the class in it' do
      content = File.read(File.join(tmp_root, 'app/events/treasury/gold_transferred_event.rb'))
      expect(content).to include("module Treasury\n").and include('  class GoldTransferredEvent < Servus::Event')
    end

    it 'keeps the namespace in the spec path' do
      expect(File).to exist(File.join(tmp_root, 'spec/events/treasury/gold_transferred_event_spec.rb'))
    end
  end

  it 'does not repeat a suffix the name already has' do
    invoke('GoldTransferredEvent')

    expect(File).to exist(File.join(tmp_root, 'app/events/gold_transferred_event.rb'))
  end

  it 'mirrors a custom events_dir in the spec path' do
    Servus.config.events_dir = 'app/domain_events'

    invoke('gold_transferred')

    expect(File).to exist(File.join(tmp_root, 'spec/domain_events/gold_transferred_event_spec.rb'))
  ensure
    Servus.config.events_dir = 'app/events'
  end
end
