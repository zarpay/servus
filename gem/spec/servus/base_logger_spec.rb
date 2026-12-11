# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Base, '.logger' do
  let(:engine_logger) { instance_spy(Logger) }
  let(:host_logger) { instance_spy(Logger) }

  after { described_class.logger = nil }

  it 'defaults to the configured logger' do
    expect(described_class.logger).to be(Servus.logger)
  end

  it 'covers the services below the class it is assigned to' do
    base  = stub_const('EngineBaseService', Class.new(described_class))
    child = stub_const('EngineChildService', Class.new(base))

    base.logger = engine_logger

    expect(child.logger).to be(engine_logger)
  end

  it 'leaves the classes beside it alone' do
    stub_const('OwnLoggerService', Class.new(described_class)).logger = engine_logger
    sibling                                                           = stub_const(
      'SiblingService',
      Class.new(described_class)
    )

    expect(sibling.logger).to be(Servus.logger)
  end

  it 'returns to the inherited logger when assigned nil' do
    klass        = stub_const('ResetService', Class.new(described_class))
    klass.logger = engine_logger
    klass.logger = nil

    expect(klass.logger).to be(Servus.logger)
  end

  describe 'in a call chain' do
    before { described_class.logger = host_logger }

    context 'when one service calls another' do
      before do
        stub_const(
          'MixedEngineService',
          Class.new(described_class) do
            def call = complete({})
          end
        ).logger = engine_logger

        stub_const(
          'MixedHostService',
          Class.new(described_class) do
            def call
              MixedEngineService.call
              complete({})
            end
          end
        ).call
      end

      it 'writes the inner service through its own logger' do
        expect(engine_logger).to have_received(:info).with(/MixedEngineService/).twice
      end

      it 'writes the outer service through its own logger' do
        expect(host_logger).to have_received(:info).with(/MixedHostService/).twice
      end
    end

    context 'when one service calls another from a spawned thread' do
      before do
        stub_const(
          'ThreadedEngineService',
          Class.new(described_class) do
            def call = complete({})
          end
        ).logger = engine_logger

        stub_const(
          'ThreadedHostService',
          Class.new(described_class) do
            def call
              Thread.new { ThreadedEngineService.call }.join
              complete({})
            end
          end
        ).call
      end

      it 'writes the service in the thread through its own logger' do
        expect(engine_logger).to have_received(:info).with(/ThreadedEngineService/).twice
      end

      it 'writes the calling service through its own logger' do
        expect(host_logger).to have_received(:info).with(/ThreadedHostService/).twice
      end
    end
  end
end
