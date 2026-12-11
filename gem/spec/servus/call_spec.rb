# frozen_string_literal: true

RSpec.describe Servus::Call do
  let(:log) { [] }

  let(:service_class) do
    steps = log
    stub_const(
      'CallOrderTest::Service',
      Class.new(Servus::Base) do
        schema arguments: {
                 type: 'object',
                 required: %w[amount],
                 properties: {
                   amount: { type: 'integer' },
                   outcome: { type: 'string', default: 'complete' }
                 }
               },
               result: { type: 'object', required: ['amount'] }

        rescue_from(ArgumentError) { |error| decline(:'ledger.unbalanced', message: "rescued #{error.message}") }

        define_method(:call) do
          steps << :call
          case outcome
          when 'complete' then complete(amount: amount)
          when 'bad_result' then complete(wrong: true)
          when 'decline' then decline(:'records.invalid', message: 'no')
          else raise ArgumentError, 'boom'
          end
        end
      end
    )
  end

  # Records where call.servus starts and finishes among the steps, and how it ended.
  let(:notification_subscriber) do
    steps = log
    Class.new do
      define_method(:start) { |*| steps << :notify_start }
      define_method(:finish) { |_name, _id, payload| steps << :"notify_#{payload[:outcome]}" }
    end.new
  end

  around do |example|
    subscription = ActiveSupport::Notifications.subscribe('call.servus', notification_subscriber)
    example.run
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  before do
    allow(Servus::Schema::Validator).to receive(:validate_arguments!).and_wrap_original do |original, *args|
      log << :validate_arguments
      original.call(*args)
    end
    allow(Servus::Schema::Validator).to receive(:validate_result!).and_wrap_original do |original, *args|
      log << :validate_result
      original.call(*args)
    end
    allow(Servus::Events::Emitter).to receive(:emit_result_events!) { log << :emit_events }
  end

  # Calls the service and returns the steps it took, letting it raise a schema error.
  def steps_of(**args)
    begin
      service_class.call(**args)
    rescue Servus::InvalidArgumentsError, Servus::InvalidResultError
      nil
    end
    log
  end

  context 'when the call completes' do
    it 'returns a completion' do
      expect(service_class.call(amount: 5)).to be_completed
    end

    it 'runs its steps in order' do
      expect(steps_of(amount: 5))
        .to eq(%i[notify_start validate_arguments call validate_result emit_events notify_complete])
    end
  end

  context 'when the arguments are invalid' do
    it 'raises InvalidArgumentsError' do
      expect { service_class.call(wrong: 1) }.to raise_error(Servus::InvalidArgumentsError)
    end

    it 'never reaches #call' do
      expect(steps_of(wrong: 1)).to eq(%i[notify_start validate_arguments notify_exception])
    end
  end

  context 'when the response breaks its schema' do
    it 'raises InvalidResultError' do
      expect { service_class.call(amount: 5, outcome: 'bad_result') }.to raise_error(Servus::InvalidResultError)
    end

    it 'emits no events' do
      expect(steps_of(amount: 5, outcome: 'bad_result'))
        .to eq(%i[notify_start validate_arguments call validate_result notify_exception])
    end
  end

  context 'when the service declines' do
    it 'returns the decline' do
      expect(service_class.call(amount: 5, outcome: 'decline')).to be_declined
    end

    it 'treats a response thrown by decline as it treats one that was returned' do
      expect(steps_of(amount: 5, outcome: 'decline'))
        .to eq(%i[notify_start validate_arguments call validate_result emit_events notify_decline])
    end
  end

  context 'when rescue_from handles an exception' do
    it 'returns the decline rescue_from chose' do
      expect(service_class.call(amount: 5, outcome: 'raise').reason.message).to eq('rescued boom')
    end

    it 'validates, reports and emits the response like any other' do
      expect(steps_of(amount: 5, outcome: 'raise'))
        .to eq(%i[notify_start validate_arguments call validate_result emit_events notify_decline])
    end
  end

  it 'reports what rescue_from returned to call.servus subscribers' do
    outcomes   = []
    subscriber = ActiveSupport::Notifications.subscribe('call.servus') { |event| outcomes << event.payload[:outcome] }

    service_class.call(amount: 5, outcome: 'raise')

    expect(outcomes).to eq([:decline])
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end
end
