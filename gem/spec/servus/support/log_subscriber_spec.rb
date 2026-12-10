# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Support::LogSubscriber do
  let(:logger) { instance_spy(Logger) }

  def service(name, &)
    stub_const(name, Class.new(Servus::Base, &)).tap { |klass| klass.logger = logger }
  end

  let(:greeter) do
    service('Greeter') do
      def initialize(**args) = @args = args
      def call = success({ greeting: 'Hi' })
    end
  end

  after do
    Servus.config.logging = true
    Servus.config.logger = nil
    Servus.config.log_filter_parameters = []
    Servus::Events::Bus.clear
  end

  describe 'call.servus' do
    it 'logs the start of a call with its arguments' do
      greeter.call(name: 'Ada')

      expect(logger).to have_received(:info).with("Calling Greeter with args: #{{ name: 'Ada' }.inspect}")
    end

    it 'logs the arguments rendered and filtered' do
      Servus.config.log_filter_parameters = %i[password]
      point = Data.define(:x, :y)

      greeter.call(at: point.new(x: 1, y: 2), password: 'secret')

      expect(logger).to have_received(:info)
        .with("Calling Greeter with args: #{{ at: { x: 1, y: 2 }, password: '[FILTERED]' }.inspect}")
    end

    it 'adds the queries the call ran, with their time' do
      MemoryDatabase.connect!
      querying = service('Querying') do
        def call = success(count: Array.new(2) { ActiveRecord::Base.connection.select_value('SELECT 1') }.sum)
      end

      querying.call

      expect(logger).to have_received(:info).with(/\AQuerying succeeded in [\d.]+ms \(2 queries, [\d.]+ms db\)\z/)
    end

    it 'logs a success with its duration in milliseconds' do
      greeter.call

      expect(logger).to have_received(:info).with(/\AGreeter succeeded in [\d.]+ms\z/)
    end

    it 'logs a failure as a warning with its duration and error' do
      service('Refusing') { def call = failure(:'records.invalid', message: 'nope') }.call

      expect(logger).to have_received(:warn).with(/\ARefusing failed in [\d.]+ms with error: records.invalid: nope\z/)
    end

    it 'logs a validation error' do
      strict = service('Strict') do
        schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }

        def initialize(id:) = @id = id
        def call = success({})
      end

      expect { strict.call(id: 'x') }.to raise_error(Servus::InvalidArgumentsError) { |error|
        expect(logger).to have_received(:error).with("Strict validation error: #{error.message}")
      }
    end

    it 'logs an uncaught exception' do
      raising = service('Raising') { def call = raise(ArgumentError, 'boom') }

      expect { raising.call }.to raise_error(ArgumentError)
      expect(logger).to have_received(:error).with('Raising uncaught exception: ArgumentError - boom')
    end

    it 'writes nothing more for an exception than the start line and the exception line' do
      raising = service('Raising') { def call = raise(ArgumentError, 'boom') }

      expect { raising.call }.to raise_error(ArgumentError)
      expect(logger).to have_received(:info).once
      expect(logger).not_to have_received(:warn)
    end
  end

  describe 'stream.servus' do
    let(:exporter) do
      service('Exporter') do
        class_attribute :fail_after_two, default: false

        def call
          stream do |out|
            out << 1
            out << 2
            failure(:account_frozen) if self.class.fail_after_two
          end
        end
      end
    end

    it 'logs how many values a stream wrote' do
      exporter.call.data.to_a

      expect(logger).to have_received(:info).with('Exporter streamed 2 values')
    end

    it 'logs a stream that failed as a warning, with how far it got' do
      exporter.fail_after_two = true
      exporter.call.data.to_a

      expect(logger).to have_received(:warn)
        .with(/\AExporter stream failed after 2 values with error: account_frozen: /)
    end

    it 'logs nothing until the stream is read' do
      exporter.call

      expect(logger).not_to have_received(:info).with(/streamed/)
    end
  end

  describe 'emit.servus' do
    it 'logs the event with its id and payload through the configured logger' do
      Servus.config.logger = logger
      received = nil
      subscription = Servus::Events::Bus.subscribe_all { |_name, _payload, metadata| received = metadata }

      Servus::Events::Bus.send(:emit, :vault_opened, { vault_id: 7 })

      payload = Regexp.escape({ vault_id: 7 }.inspect)
      line = /\A#{Regexp.escape("[#{received.id}] Event :vault_opened")} \([\d.]+ms\) #{payload}\z/
      expect(logger).to have_received(:info).with(line)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscription)
    end
  end

  context 'when config.logging is false' do
    before do
      Servus.config.logging = false
      Servus.config.logger = logger
    end

    it 'writes no line for a call' do
      greeter.call(name: 'Ada')
      service('Refusing') { def call = failure(:'records.invalid', message: 'nope') }.call
      raising = service('Raising') { def call = raise(ArgumentError, 'boom') }
      expect { raising.call }.to raise_error(ArgumentError)

      expect(logger).not_to have_received(:info)
      expect(logger).not_to have_received(:warn)
      expect(logger).not_to have_received(:error)
    end

    it 'writes no line for a stream' do
      service('Exporter') { def call = stream { |out| out << 1 } }.call.data.to_a

      expect(logger).not_to have_received(:info)
    end

    it 'writes no line for an event' do
      Servus::Events::Bus.send(:emit, :vault_opened, { vault_id: 7 })

      expect(logger).not_to have_received(:info)
    end

    it 'still publishes the notifications' do
      events = []
      ActiveSupport::Notifications.subscribed(->(event) { events << event.name }, /\.servus\z/) { greeter.call }

      expect(events).to include('call.servus')
    end
  end

  describe '.attach!' do
    it 'subscribes only once' do
      described_class.attach!
      described_class.attach!

      greeter.call

      expect(logger).to have_received(:info).with(/\AGreeter succeeded/).once
    end
  end
end
