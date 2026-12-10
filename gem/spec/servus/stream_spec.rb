# frozen_string_literal: true

RSpec.describe Servus::Stream do
  # A service that streams the rows it is given, then ends as the example tells it to.
  before do
    stub_const(
      'Reports::LedgerExport',
      Class.new(Servus::Base) do
        schema stream: { type: 'object', required: ['id'] }
        rescue_from ZeroDivisionError, use: :'ledger.unavailable'
        class_attribute :ending, default: proc {}

        def initialize(rows:)
          @rows = rows
        end

        def call
          stream do |out|
            @rows.each { |row| out << row }
            instance_exec(out, &self.class.ending)
          end
        end
      end
    )
  end

  def service(stream_validation: nil, &ending)
    Reports::LedgerExport.tap do |exporter|
      exporter.stream_validation(stream_validation) if stream_validation
      exporter.ending = ending if ending
    end
  end

  let(:rows) { [{ id: 1 }, { id: 2 }] }

  def stream_of(rows, **, &)
    service(**, &).call(rows: rows).data
  end

  describe 'a service that streams' do
    it 'returns a success whose data is a stream' do
      response = service.call(rows: rows)

      expect(response).to be_success
      expect(response.data).to be_a(described_class)
    end

    it 'does not run the block until the stream is read' do
      produced = []
      stream   = stream_of(rows) { produced << :ran }

      expect { stream.to_a }.to change { produced }.from([]).to([:ran])
    end

    it 'fails before streaming as any service does' do
      stub_const(
        'Reports::Refused',
        Class.new(Servus::Base) do
          def call
            failure(:account_frozen)
            stream { |out| out << 1 }
          end
        end
      )

      expect(Reports::Refused.call).to be_service_failure(:account_frozen)
    end
  end

  describe '#each' do
    it 'yields each value the service writes, in order' do
      expect(stream_of(rows).to_a).to eq(rows)
    end

    it 'is enumerable' do
      expect(stream_of(rows).map { |row| row[:id] }).to eq([1, 2])
    end

    it 'leaves the stream without an error when it reaches the end' do
      stream = stream_of(rows).each { nil }

      expect(stream.error).to be_nil
    end
  end

  describe 'a stream that fails' do
    it 'stops where the service fails it, keeping the error' do
      stream = stream_of(rows) do |out|
        failure(:account_frozen)
        out << { id: 3 }
      end

      expect(stream.to_a).to eq(rows)
      expect(stream.error.code).to eq(:account_frozen)
    end

    it 'stops where a guard in the block does not pass' do
      guard  = Class.new(Servus::Guard) { def verify = failure(:account_frozen) }
      stream = stream_of(rows) { guard.enforce! }

      expect(stream.to_a).to eq(rows)
      expect(stream.error.code).to eq(:account_frozen)
    end

    it 'checks the failure data against the catalog entry' do
      stub_const(
        'Treasury::Export',
        Class.new(Servus::Base) do
          def call
            stream { failure(:'treasury.insufficient_funds', data: { available: 'ten' }) }
          end
        end
      )

      expect { Treasury::Export.call.data.to_a }.to raise_error(Servus::InvalidResultError, %r{`/available`})
    end

    it 'fails with what rescue_from declares for an exception' do
      stream = stream_of(rows) { 1 / 0 }

      expect(stream.to_a).to eq(rows)
      expect(stream.error).to have_attributes(kind: :unavailable, cause: an_instance_of(ZeroDivisionError))
    end

    it 'raises an exception the service declares nothing for' do
      expect { stream_of(rows) { raise ArgumentError, 'boom' }.to_a }.to raise_error(ArgumentError, 'boom')
    end

    it "raises the reader's own exception, even one rescue_from declares" do
      stream = stream_of(rows)

      expect { stream.each { 1 / 0 } }.to raise_error(ZeroDivisionError)
      expect(stream.error).to be_nil
    end
  end

  describe 'stream validation' do
    let(:rows) { [{ id: 1 }, { name: 'no id' }] }

    it 'checks only the first value by default' do
      expect(stream_of(rows).to_a).to eq(rows)
      expect { stream_of(rows.reverse).to_a }
        .to raise_error(Servus::InvalidStreamError, /Invalid stream value from Reports::LedgerExport/)
    end

    it 'checks every value with :all' do
      expect { stream_of(rows, stream_validation: :all).to_a }.to raise_error(Servus::InvalidStreamError)
    end

    it 'checks nothing with :off' do
      expect(stream_of(rows.reverse, stream_validation: :off).to_a).to eq(rows.reverse)
    end

    it 'follows config.stream_validation for a service that sets none' do
      Servus.config.stream_validation = :off

      expect(stream_of(rows.reverse).to_a).to eq(rows.reverse)
    ensure
      Servus.config.stream_validation = :first
    end
  end

  describe 'what is reported when a read ends' do
    it 'logs how many values were written' do
      logger         = instance_spy(Logger)
      service.logger = logger

      service.call(rows: rows).data.to_a

      expect(logger).to have_received(:info).with('Reports::LedgerExport streamed 2 values')
    end

    it 'sends a stream.servus notification with the value count and the error' do
      payloads   = []
      subscriber = ActiveSupport::Notifications.subscribe('stream.servus') { |event| payloads << event.payload }

      stream_of(rows) { failure(:account_frozen) }.to_a

      expect(payloads).to contain_exactly(
        include(service: Reports::LedgerExport, written: 2, error: have_attributes(code: :account_frozen))
      )
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
  end
end
