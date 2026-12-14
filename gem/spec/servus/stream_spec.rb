# frozen_string_literal: true

RSpec.describe Servus::Stream do
  # A service that streams the rows it is given, then ends as the example tells it to.
  before do
    stub_const(
      'Reports::LedgerExport',
      Class.new(Servus::Base) do
        schema(
          arguments: {
            type: 'object',
            required: %w[rows],
            properties: {
              rows: { type: 'array' }
            }
          },
          stream: { type: 'object', required: ['id'] }
        )
        rescue_from ZeroDivisionError, use: :'ledger.unavailable'
        class_attribute :ending, default: proc {}

        def call
          stream do |out|
            rows.each { |row| out << row }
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
    it 'returns a completion whose data is a stream' do
      expect(service.call(rows: rows)).to have_attributes(completed?: true, data: be_a(described_class))
    end

    it 'does not run the block until the stream is read' do
      produced = []
      stream   = stream_of(rows) { produced << :ran }

      expect { stream.to_a }.to change { produced }.from([]).to([:ran])
    end

    it 'declines before streaming as any service does' do
      stub_const(
        'Reports::Refused',
        Class.new(Servus::Base) do
          def call
            decline(:account_frozen)
            stream { |out| out << 1 }
          end
        end
      )

      expect(Reports::Refused.call).to be_declined(:account_frozen)
    end
  end

  describe '#each' do
    it "runs the reader's block in its own context" do
      stream = Servus.with_context(actor: 'producer') { stream_of(rows) }
      actors = Servus.with_context(actor: 'reader') { stream.map { Servus.context.actor } }

      expect(actors).to eq(%w[reader reader])
    end

    it 'restores the last reader when another context finishes the enumeration' do
      reader = stream_of(rows).each
      Servus.with_context(actor: 'first') { reader.next }

      Servus.with_context(actor: 'last') do
        expect { loop { reader.next } }.not_to(change { Servus.context })
      end
    end

    it "keeps the producing call's context when resuming under another reader" do
      seen   = nil
      stream = Servus.with_context(actor: 'producer', correlation_id: 'original', tenant: 'source') do
        stream_of(rows) { seen = Servus.context }
      end
      reader = stream.each
      Servus.with_context(actor: 'first') { reader.next }
      Servus.with_context(actor: 'last') { loop { reader.next } }

      expect(seen).to have_attributes(
        actor: 'producer', correlation_id: 'original', causation_id: a_kind_of(String), attributes: { tenant: 'source' }
      )
    end

    it 'returns an enumerator over the rows when called without a block' do
      expect(stream_of(rows).each.to_a).to eq(rows)
    end

    it "keeps the reader's context between calls to Enumerator#next" do
      reader = Servus.with_context(actor: 'producer') { stream_of(rows).each }

      Servus.with_context(actor: 'reader') do
        expect { reader.next }.not_to(change { Servus.context })
      ensure
        # Finish the producer so its context cannot leak into other examples.
        loop { reader.next }
      end
    end

    it 'yields each value the service writes, in order' do
      expect(stream_of(rows).to_a).to eq(rows)
    end

    it 'is enumerable' do
      expect(stream_of(rows).map { |row| row[:id] }).to eq([1, 2])
    end

    it 'leaves the stream without a reason when it reaches the end' do
      stream = stream_of(rows).each { nil }

      expect(stream.reason).to be_nil
    end
  end

  describe 'a stream that declines' do
    # Reads the stream to its end and returns it, so its reason can be checked.
    def read(stream)
      stream.tap(&:to_a)
    end

    context 'when the service declines it' do
      subject(:stream) do
        stream_of(rows) do |out|
          decline(:account_frozen)
          out << { id: 3 }
        end
      end

      it 'stops where the service declines it' do
        expect(stream.to_a).to eq(rows)
      end

      it 'keeps the reason' do
        expect(read(stream).reason.code).to eq(:account_frozen)
      end
    end

    context 'when a guard in the block does not pass' do
      subject(:stream) do
        guard = Class.new(Servus::Guard) { def verify = decline(:account_frozen) }
        stream_of(rows) { guard.enforce! }
      end

      it 'stops where the guard does not pass' do
        expect(stream.to_a).to eq(rows)
      end

      it "keeps the guard's reason" do
        expect(read(stream).reason.code).to eq(:account_frozen)
      end
    end

    it 'checks the decline data against the catalog entry' do
      stub_const(
        'Treasury::Export',
        Class.new(Servus::Base) do
          def call
            stream { decline(:'treasury.insufficient_funds', data: { available: 'ten' }) }
          end
        end
      )

      expect { Treasury::Export.call.data.to_a }.to raise_error(Servus::InvalidResultError, %r{`/available`})
    end

    context 'when the block raises an exception rescue_from declares' do
      subject(:stream) { stream_of(rows) { 1 / 0 } }

      it 'stops where the exception is raised' do
        expect(stream.to_a).to eq(rows)
      end

      it 'declines with what rescue_from declares' do
        expect(read(stream).reason).to have_attributes(kind: :unavailable, cause: an_instance_of(ZeroDivisionError))
      end
    end

    it 'raises an exception the service declares nothing for' do
      expect { stream_of(rows) { raise ArgumentError, 'boom' }.to_a }.to raise_error(ArgumentError, 'boom')
    end

    context "when the reader's own block raises" do
      subject(:stream) { stream_of(rows) }

      def read_dividing_by_zero(stream)
        stream.each { 1 / 0 }
      rescue ZeroDivisionError
        stream
      end

      it "raises the reader's own exception, even one rescue_from declares" do
        expect { stream.each { 1 / 0 } }.to raise_error(ZeroDivisionError)
      end

      it 'leaves the stream without a reason' do
        expect(read_dividing_by_zero(stream).reason).to be_nil
      end
    end
  end

  describe 'stream validation' do
    let(:rows) { [{ id: 1 }, { name: 'no id' }] }

    it 'does not check values after the first by default' do
      expect(stream_of(rows).to_a).to eq(rows)
    end

    it 'checks the first value by default' do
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

    it 'has no mode of its own until the service sets one' do
      expect(service.stream_validation_mode).to be_nil
    end

    it "gives a subclass its parent's mode" do
      subclass = Class.new(service(stream_validation: :all))

      expect(subclass.stream_validation_mode).to eq(:all)
    end

    it "keeps a subclass's own mode from its parent" do
      parent   = service(stream_validation: :all)
      subclass = Class.new(parent) { stream_validation :off }

      expect([parent.stream_validation_mode, subclass.stream_validation_mode]).to eq(%i[all off])
    end

    it 'refuses a mode it does not know on a service' do
      expect { service(stream_validation: :everything) }
        .to raise_error(ArgumentError, /stream validation must be one of \[:first, :all, :off\]/)
    end

    it 'refuses a mode it does not know in config' do
      expect { Servus.config.stream_validation = :everything }.to raise_error(ArgumentError)
    end

    it 'raises an invalid value past a rescue_from StandardError' do
      klass = Class.new(Reports::LedgerExport) do
        stream_validation :all
        rescue_from StandardError, use: :account_frozen
      end

      expect { klass.call(rows: rows).data.to_a }.to raise_error(Servus::InvalidStreamError)
    end
  end

  describe 'what is reported when a read ends' do
    it 'logs how many values were written' do
      logger         = instance_spy(Logger)
      service.logger = logger

      service.call(rows: rows).data.to_a

      expect(logger).to have_received(:info).with('Reports::LedgerExport streamed 2 values')
    end

    it 'sends a stream.servus notification with the value count and the reason' do
      payloads   = []
      subscriber = ActiveSupport::Notifications.subscribe('stream.servus') { |event| payloads << event.payload }

      stream_of(rows) { decline(:account_frozen) }.to_a

      expect(payloads).to contain_exactly(
        include(service: Reports::LedgerExport, written: 2, reason: have_attributes(code: :account_frozen))
      )
    ensure
      ActiveSupport::Notifications.unsubscribe(subscriber)
    end
  end
end
