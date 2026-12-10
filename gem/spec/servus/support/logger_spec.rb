# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Support::Logger do
  describe '.logger' do
    after { Servus.config.logger = nil }

    it 'is the configured logger' do
      configured = Logger.new(File::NULL)
      Servus.config.logger = configured

      expect(described_class.logger).to be(configured)
    end

    it 'falls back to Rails.logger when Rails is loaded' do
      rails_logger = Logger.new(File::NULL)
      stub_const('Rails', Class.new { define_singleton_method(:logger) { rails_logger } })

      expect(described_class.logger).to be(rails_logger)
    end

    it 'falls back to a $stdout logger outside Rails' do
      hide_const('Rails')

      expect(described_class.logger).to be_a(Logger)
    end

    it 'picks up a Rails logger set after Servus first read one' do
      described_class.logger
      rails_logger = Logger.new(File::NULL)
      stub_const('Rails', Class.new { define_singleton_method(:logger) { rails_logger } })

      expect(described_class.logger).to be(rails_logger)
    end
  end

  describe '.log_schema_override' do
    it 'writes through the configured logger' do
      configured = instance_spy(Logger)
      Servus.config.logger = configured

      described_class.log_schema_override('core')

      expect(configured).to have_received(:warn).with(a_string_including('"core"'))
    ensure
      Servus.config.logger = nil
    end
  end

  describe 'removed call logging' do
    it 'no longer offers the per-call logging methods; LogSubscriber writes those lines' do
      %i[log_call log_result log_success log_failure log_event log_validation_error log_stream log_exception]
        .each { |method| expect(described_class).not_to respond_to(method) }
    end
  end

  describe '.log_parameters' do
    it 'returns arguments verbatim by default' do
      expect(described_class.log_parameters({ token: 'ps_supersecret', name: 'ok' }))
        .to eq({ token: 'ps_supersecret', name: 'ok' })
    end

    it 'renders value objects before filtering' do
      point = Data.define(:x, :token)
      Servus.config.log_filter_parameters = %i[token]

      expect(described_class.log_parameters({ at: point.new(x: 1, token: 'hide') }))
        .to eq({ at: { x: 1, token: '[FILTERED]' } })
    ensure
      Servus.config.log_filter_parameters = []
    end

    context 'with log_filter_parameters configured' do
      before { Servus.config.log_filter_parameters = %i[passw token auth] }
      after { Servus.config.log_filter_parameters = [] }

      it 'filters matching argument values' do
        expect(described_class.log_parameters({ token: 'ps_supersecret', name: 'ok' }))
          .to eq({ token: '[FILTERED]', name: 'ok' })
      end

      it 'filters partial-match keys like raw_token and password' do
        expect(described_class.log_parameters({ raw_token: 'abc', password: 'hunter2' }))
          .to eq({ raw_token: '[FILTERED]', password: '[FILTERED]' })
      end

      it 'filters auth-prefixed keys wholesale, including nested values' do
        rendered = described_class.log_parameters({ auth_hash: { credentials: { token: 'ya29.secret' } } }).inspect

        expect(rendered).to include('[FILTERED]')
        expect(rendered).not_to include('ya29.secret')
      end

      it 'applies a reassigned filter list on the next call' do
        expect(described_class.log_parameters({ wand: 'elder' })).to eq({ wand: 'elder' })

        Servus.config.log_filter_parameters = %i[wand]

        expect(described_class.log_parameters({ wand: 'elder' })).to eq({ wand: '[FILTERED]' })
      end
    end
  end
end
