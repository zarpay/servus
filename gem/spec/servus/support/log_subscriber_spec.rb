# frozen_string_literal: true

require 'spec_helper'
require 'spec_support/memory_database'

RSpec.describe Servus::Support::LogSubscriber do
  let(:logger) { instance_spy(Logger) }

  def service(name, &)
    stub_const(name, Class.new(Servus::Base, &)).tap { |klass| klass.logger = logger }
  end

  # Runs the block and returns the exception it raised, or nil.
  def raised_by
    yield
    nil
  rescue StandardError => e
    e
  end

  let(:greeter) do
    service('Greeter') do
      schema arguments: {
        type: 'object',
        properties: {
          name: { type: 'string' },
          password: { type: 'string' }
        }
      }

      def call = complete({ greeting: 'Hi' })
    end
  end

  after do
    Servus.config.logging               = true
    Servus.config.logger                = nil
    Servus.config.log_filter_parameters = []
    Servus::Events::Bus.clear
  end

  describe 'call.servus' do
    it 'logs the start of a call with its arguments' do
      greeter.call(name: 'Ada')

      expect(logger).to have_received(:info).with("Calling Greeter with args: #{{ name: 'Ada' }.inspect}")
    end

    it 'logs the arguments filtered' do
      Servus.config.log_filter_parameters = %i[password]

      greeter.call(name: 'Ada', password: 'secret')

      expect(logger).to have_received(:info)
        .with("Calling Greeter with args: #{{ name: 'Ada', password: '[FILTERED]' }.inspect}")
    end

    it 'adds the queries the call ran, with their time' do
      MemoryDatabase.connect!
      querying = service('Querying') do
        def call = complete(count: Array.new(2) { ActiveRecord::Base.connection.select_value('SELECT 1') }.sum)
      end

      querying.call

      expect(logger).to have_received(:info).with(/\AQuerying completed in [\d.]+ms \(2 queries, [\d.]+ms db\)\z/)
    end

    it 'logs a completion with its duration in milliseconds' do
      greeter.call

      expect(logger).to have_received(:info).with(/\AGreeter completed in [\d.]+ms\z/)
    end

    it 'logs a decline as a warning with its duration and reason' do
      service('Refusing') { def call = decline(:'records.invalid', message: 'nope') }.call

      expect(logger).to have_received(:warn)
        .with(/\ARefusing declined in [\d.]+ms with reason: records.invalid: nope\z/)
    end

    it 'names the exception a rescue_from turned into the decline' do
      rescuing = service('Rescuing') do
        rescue_from(ArgumentError, use: :'records.invalid')

        def call = raise(ArgumentError, 'zone gone')
      end

      rescuing.call

      expect(logger).to have_received(:warn)
        .with(/with reason: records.invalid: .* \(caused by ArgumentError: zone gone\)\z/)
    end

    context 'with invalid arguments' do
      let(:strict) do
        service('Strict') do
          schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }

          def call = complete({})
        end
      end

      it 'raises the validation error' do
        expect { strict.call(id: 'x') }.to raise_error(Servus::InvalidArgumentsError)
      end

      it 'logs the validation error' do
        error = raised_by { strict.call(id: 'x') }

        expect(logger).to have_received(:error).with("Strict validation error: #{error.message}")
      end
    end

    context 'with an uncaught exception' do
      let(:raising) { service('Raising') { def call = raise(ArgumentError, 'boom') } }

      it 're-raises the exception' do
        expect { raising.call }.to raise_error(ArgumentError, 'boom')
      end

      it 'logs the exception' do
        raised_by { raising.call }

        expect(logger).to have_received(:error).with('Raising uncaught exception: ArgumentError - boom')
      end

      it 'writes only the start line at info level' do
        raised_by { raising.call }

        expect(logger).to have_received(:info).once
      end

      it 'writes no warning' do
        raised_by { raising.call }

        expect(logger).not_to have_received(:warn)
      end
    end
  end

  describe 'stream.servus' do
    let(:exporter) do
      service('Exporter') do
        class_attribute :decline_after_two, default: false

        def call
          stream do |out|
            out << 1
            out << 2
            decline(:account_frozen) if self.class.decline_after_two
          end
        end
      end
    end

    it 'logs how many values a stream wrote' do
      exporter.call.data.to_a

      expect(logger).to have_received(:info).with('Exporter streamed 2 values')
    end

    it 'logs a stream that declined as a warning, with how far it got' do
      exporter.decline_after_two = true
      exporter.call.data.to_a

      expect(logger).to have_received(:warn)
        .with(/\AExporter stream declined after 2 values with reason: account_frozen: /)
    end

    it 'logs nothing until the stream is read' do
      exporter.call

      expect(logger).not_to have_received(:info).with(/streamed/)
    end
  end

  describe 'emit.servus' do
    it 'logs the event with its id and payload through the configured logger' do
      Servus.config.logger = logger
      received             = nil
      subscription         = Servus::Events::Bus.subscribe_all { |_name, _payload, metadata| received = metadata }

      Servus::Events::Bus.send(:emit, :vault_opened, { vault_id: 7 })

      payload = Regexp.escape({ vault_id: 7 }.inspect)
      line    = /\A#{Regexp.escape("[#{received.id}] Event :vault_opened")} \([\d.]+ms\) #{payload}\z/
      expect(logger).to have_received(:info).with(line)
    ensure
      ActiveSupport::Notifications.unsubscribe(subscription)
    end

    it 'logs only the payload when a handler raises' do
      Servus.config.logger = logger
      router               = Class.new do
        def resolve(*)
          raise 'boom'
        end
      end
      allow(Servus.config).to receive(:routers).and_return([router.new])

      begin
        Servus::Events::Bus.send(:emit, :vault_opened, { vault_id: 7 })
      rescue RuntimeError
        nil
      end

      payload = Regexp.escape({ vault_id: 7 }.inspect)
      expect(logger).to have_received(:info).with(/Event :vault_opened \([\d.]+ms\) #{payload}\z/)
    end
  end

  context 'when config.logging is false' do
    before do
      Servus.config.logging = false
      Servus.config.logger  = logger
    end

    context 'with a call that completes, one that declines and one that raises' do
      let!(:raised) do
        greeter.call(name: 'Ada')
        service('Refusing') { def call = decline(:'records.invalid', message: 'nope') }.call
        raised_by { service('Raising') { def call = raise(ArgumentError, 'boom') }.call }
      end

      it 'still raises the exception' do
        expect(raised).to be_a(ArgumentError)
      end

      it 'writes no info line' do
        expect(logger).not_to have_received(:info)
      end

      it 'writes no warn line' do
        expect(logger).not_to have_received(:warn)
      end

      it 'writes no error line' do
        expect(logger).not_to have_received(:error)
      end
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

      expect(logger).to have_received(:info).with(/\AGreeter completed/).once
    end
  end
end
