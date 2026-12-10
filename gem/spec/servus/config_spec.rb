# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Config do
  describe 'Servus.configure' do
    after { Servus.config.tests_dir = 'spec' }

    it 'yields the configuration for modification' do
      Servus.configure { |config| config.tests_dir = 'test' }

      expect(Servus.config.tests_dir).to eq('test')
    end

    it 'yields the same singleton returned by Servus.config' do
      expect { |b| Servus.configure(&b) }.to yield_with_args(Servus.config)
    end
  end

  describe '#services_dir' do
    let(:default_dir) { 'app/services' }

    it 'defaults to app/services' do
      expect(Servus.config.services_dir).to eq(default_dir)
    end

    it 'can be customized' do
      Servus.config.services_dir = 'app/domain'
      expect(Servus.config.services_dir).to eq('app/domain')
    end

    after { Servus.config.services_dir = default_dir }
  end

  describe '#events_dir' do
    let(:default_dir) { 'app/events' }

    it 'defaults to app/events' do
      expect(Servus.config.events_dir).to eq(default_dir)
    end

    it 'can be customized' do
      Servus.config.events_dir = 'app/domain_events'
      expect(Servus.config.events_dir).to eq('app/domain_events')
    end

    after { Servus.config.events_dir = default_dir }
  end

  describe '#guards_dir' do
    let(:default_dir) { 'app/guards' }

    it 'defaults to app/guards' do
      expect(Servus.config.guards_dir).to eq(default_dir)
    end

    it 'can be customized' do
      Servus.config.guards_dir = 'lib/guards'
      expect(Servus.config.guards_dir).to eq('lib/guards')
    end

    after { Servus.config.guards_dir = default_dir }
  end

  describe '#tests_dir' do
    let(:default_dir) { 'spec' }

    it 'defaults to spec' do
      expect(Servus.config.tests_dir).to eq(default_dir)
    end

    it 'can be customized' do
      Servus.config.tests_dir = 'test'
      expect(Servus.config.tests_dir).to eq('test')
    end

    after { Servus.config.tests_dir = default_dir }
  end

  describe '#require_service_arguments_schema' do
    it 'defaults to false' do
      expect(Servus.config.require_service_arguments_schema).to be false
    end

    it 'can be enabled' do
      Servus.config.require_service_arguments_schema = true
      expect(Servus.config.require_service_arguments_schema).to be true
    end

    after { Servus.config.require_service_arguments_schema = false }
  end

  describe '#require_service_result_schema' do
    it 'defaults to false' do
      expect(Servus.config.require_service_result_schema).to be false
    end

    it 'can be enabled' do
      Servus.config.require_service_result_schema = true
      expect(Servus.config.require_service_result_schema).to be true
    end

    after { Servus.config.require_service_result_schema = false }
  end

  describe '#require_event_payload_schema' do
    it 'defaults to false' do
      expect(Servus.config.require_event_payload_schema).to be false
    end

    it 'can be enabled' do
      Servus.config.require_event_payload_schema = true
      expect(Servus.config.require_event_payload_schema).to be true
    end

    after { Servus.config.require_event_payload_schema = false }
  end

  describe '#logging' do
    after { Servus.config.logging = true }

    it 'defaults to true' do
      expect(Servus.config.logging).to be true
    end

    it 'can be turned off' do
      Servus.config.logging = false
      expect(Servus.config.logging).to be false
    end

    it 'no longer offers an event payload enricher' do
      expect(Servus.config).not_to respond_to(:event_payload_enricher=, :enrich_event_payload)
    end
  end

  describe '#log_filter_parameters' do
    after { Servus.config.log_filter_parameters = [] }

    it 'defaults to an empty list' do
      expect(Servus.config.log_filter_parameters).to eq([])
    end

    it 'can be customized' do
      Servus.config.log_filter_parameters = %i[token]
      expect(Servus.config.log_filter_parameters).to eq(%i[token])
    end

    it 'freezes the assigned list so it cannot be mutated in place' do
      Servus.config.log_filter_parameters = %i[token]
      expect { Servus.config.log_filter_parameters << :wand }.to raise_error(FrozenError)
    end

    context 'when reassigned after the parameter filter was built' do
      let!(:stale_filter) do
        Servus.config.log_filter_parameters = %i[token]
        Servus.config.parameter_filter
      end

      before { Servus.config.log_filter_parameters = %i[wand] }

      it 'rebuilds the memoized parameter filter' do
        expect(Servus.config.parameter_filter).not_to be(stale_filter)
      end

      it 'filters with the reassigned list' do
        expect(Servus.config.parameter_filter.filter({ wand: 'elder' })).to eq({ wand: '[FILTERED]' })
      end
    end
  end

  describe '#logger' do
    after { Servus.config.logger = nil }

    it 'defaults to nil, leaving Servus to resolve one' do
      expect(Servus.config.logger).to be_nil
    end
  end
end
