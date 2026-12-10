# frozen_string_literal: true

require 'spec_helper'
require 'servus/extensions/async/ext'

RSpec.describe 'Servus notifications' do
  def notifications(pattern)
    events = []
    ActiveSupport::Notifications.subscribed(->(event) { events << event }, pattern) do
      yield
    rescue StandardError
      nil
    end
    events
  end

  def service(name, &)
    stub_const(name, Class.new(Servus::Base, &))
  end

  let(:payload_event) do
    stub_const('InstrumentedEvent', Class.new(Servus::Event) do
      event_name :instrumented

      schema payload: { type: 'object', required: ['id'], properties: { id: { type: 'integer' } } }
    end)
  end

  after { Servus::Events::Bus.clear }

  describe 'call.servus' do
    it 'reports a success with the service, its args and the response' do
      greeter = service('Greeter') do
        def initialize(name:) = @name = name
        def call = success({ greeting: "Hi #{@name}" })
      end

      event = notifications('call.servus') { greeter.call(name: 'Ada') }.sole

      expect(event.payload).to include(service: greeter, args: { name: 'Ada' }, outcome: :success)
      expect(event.payload[:response].data).to eq({ greeting: 'Hi Ada' })
    end

    it 'reports a failure response as :failure' do
      failing = service('Failing') { def call = failure(:'records.invalid', message: 'nope') }

      event = notifications('call.servus') { failing.call }.sole

      expect(event.payload).to include(outcome: :failure)
      expect(event.payload[:response].error.message).to eq('nope')
    end

    it 'reports failure! as :failure' do
      failing = service('FailingBang') { def call = failure(:'records.invalid', message: 'nope') }

      expect(notifications('call.servus') { failing.call }.sole.payload).to include(outcome: :failure)
    end

    it 'reports a failed guard as a :failure' do
      stub_const('FrozenGuard', Class.new(Servus::Guard) { def verify = failure(:account_frozen) })
      guarded = service('Guarded') do
        def call
          FrozenGuard.enforce!
          success({})
        end
      end

      event = notifications('call.servus') { guarded.call }.sole

      expect(event.payload).to include(outcome: :failure)
      expect(event.payload[:response].error.code).to eq(:account_frozen)
    end

    it 'reports arguments that fail their schema as an InvalidArgumentsError' do
      strict = service('StrictArguments') do
        schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }

        def initialize(id:) = @id = id
        def call = success({})
      end

      event = notifications('call.servus') { strict.call(id: 'x') }.sole

      expect(event.payload).to include(outcome: :exception)
      expect(event.payload[:exception_object]).to be_a(Servus::InvalidArgumentsError)
    end

    it 'reports a result that fails its schema as an InvalidResultError' do
      strict = service('StrictResult') do
        schema result: { type: 'object', required: ['id'] }

        def call = success({})
      end

      event = notifications('call.servus') { strict.call }.sole

      expect(event.payload).to include(outcome: :exception)
      expect(event.payload[:exception_object]).to be_a(Servus::InvalidResultError)
    end

    it 'reports an emitted event payload that fails its schema as an InvalidEventError' do
      payload_event
      emitting = service('BadEmitter') do
        emits :instrumented, on: :success, with: ->(_) { { id: 'x' } }

        def call = success({})
      end

      event = notifications('call.servus') { emitting.call }.sole

      expect(event.payload).to include(outcome: :exception)
      expect(event.payload[:exception_object]).to be_a(Servus::InvalidEventError)
    end

    it 'reports an event emitted from the body with a payload that fails its schema as an InvalidEventError' do
      event_class = payload_event
      emitting = service('BodyEmitter') do
        define_method(:call) do
          event_class.emit({ id: 'x' })
          success({})
        end
      end

      event = notifications('call.servus') { emitting.call }.sole

      expect(event.payload).to include(outcome: :exception)
      expect(event.payload[:exception_object]).to be_a(Servus::InvalidEventError)
    end

    it 'reports any other raised error as :exception' do
      raising = service('Raising') { def call = raise(ArgumentError, 'boom') }

      event = notifications('call.servus') { raising.call }.sole

      expect(event.payload).to include(outcome: :exception)
      expect(event.payload[:exception_object]).to be_a(ArgumentError)
      expect(event.payload).not_to have_key(:response)
    end

    it 'reports a throw out of the call as :exception' do
      throwing = service('Throwing') { def call = throw(:escape) }

      expect(notifications('call.servus') { catch(:escape) { throwing.call } }.sole.payload)
        .to include(outcome: :exception)
    end

    it 'reports a ValidationError raised from the body as :exception' do
      raising = service('RaisingValidation') do
        def call = raise(Servus::ValidationError, 'body')
      end

      expect(notifications('call.servus') { raising.call }.sole.payload).to include(outcome: :exception)
    end

    it 'reports an exception that rescue_from handles as the failure the caller gets' do
      rescued = service('Rescued') do
        rescue_from ArgumentError, use: :'ledger.unbalanced'

        def call = raise(ArgumentError, 'boom')
      end

      event = notifications('call.servus') { rescued.call }.sole

      expect(event.payload).to include(outcome: :failure)
      expect(event.payload).not_to have_key(:exception_object)
      expect(event.payload[:response].error.kind).to eq(:internal)
      expect(event.payload[:response].error.cause.message).to eq('boom')
    end

    # rescue_from answers what the service's own code raises. Arguments that
    # break the schema are the caller's mistake, and still raise.
    it 'reports invalid arguments as :exception, even with a rescue_from for them' do
      rescued = service('RescuedValidation') do
        schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }
        rescue_from Servus::ValidationError, use: :'records.invalid'

        def initialize(id:) = @id = id
        def call = success({})
      end

      events = notifications('call.servus') do
        expect { rescued.call(id: 'x') }.to raise_error(Servus::InvalidArgumentsError)
      end
      expect(events.sole.payload).to include(outcome: :exception)
    end

    it 'filters args with the configured log filter' do
      Servus.config.log_filter_parameters = %i[password]
      login = service('Login') do
        def initialize(**args) = @args = args
        def call = success({})
      end

      event = notifications('call.servus') { login.call(user: 'ada', password: 'secret') }.sole

      expect(event.payload[:args]).to eq({ user: 'ada', password: '[FILTERED]' })
    ensure
      Servus.config.log_filter_parameters = []
    end

    it 'reports a nested call before the call around it, each with its own outcome' do
      strict = service('StrictInner') do
        schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }

        def initialize(id:) = @id = id
        def call = success({})
      end
      outer = service('Outer') do
        define_method(:call) { strict.call(id: 'x') }
      end

      events = notifications('call.servus') { outer.call }

      expect(events.map { |event| event.payload.values_at(:service, :outcome) })
        .to eq([[strict, :exception], [outer, :exception]])
    end
  end

  describe 'call.servus context and timing' do
    it "counts the call's database queries and their time, nested calls included" do
      MemoryDatabase.connect!
      inner = service('CountedInner') { def call = success(n: ActiveRecord::Base.connection.select_value('SELECT 1')) }
      outer = service('CountedOuter') do
        define_method(:call) do
          ActiveRecord::Base.connection.select_value('SELECT 1')
          success(n: inner.call.data[:n])
        end
      end

      events = notifications('call.servus') { outer.call }

      expect(events.map { |event| event.payload[:db_queries] }).to eq([1, 2])
      expect(events.last.payload).to include(db_cached_queries: 0, db_runtime_ms: a_value >= 0)
    end

    let(:uuid) { /\A[0-9a-f-]{36}\z/ }

    let(:inner) { service('InnerCall') { def call = success({}) } }
    let(:outer) do
      called = inner
      service('OuterCall') do
        define_method(:call) do
          called.call
          success({})
        end
      end
    end

    it 'carries the call id and correlation id the service runs with' do
      seen = nil
      probe = service('Probe') do
        define_method(:call) do
          seen = Servus.context
          success({})
        end
      end

      payload = notifications('call.servus') { probe.call }.sole.payload

      expect(payload).to include(call_id: seen.call_id, correlation_id: seen.correlation_id, parent_call_id: nil)
      expect(payload[:call_id]).to match(uuid)
    end

    it 'names the call a nested call was made in, sharing its correlation' do
      inner_event, outer_event = notifications('call.servus') { outer.call }

      expect(inner_event.payload[:parent_call_id]).to eq(outer_event.payload[:call_id])
      expect(inner_event.payload[:correlation_id]).to eq(outer_event.payload[:correlation_id])
      expect(inner_event.payload[:call_id]).not_to eq(outer_event.payload[:call_id])
    end

    it 'gives separate top-level calls separate correlations' do
      events = notifications('call.servus') { 2.times { inner.call } }

      expect(events.map { |event| event.payload[:correlation_id] }.uniq.size).to eq(2)
    end

    it 'carries the code and kind of a failure' do
      failing = service('KindFailing') { def call = failure(:account_frozen) }

      payload = notifications('call.servus') { failing.call }.sole.payload

      expect(payload).to include(outcome: :failure, code: :account_frozen, kind: :conflict)
    end

    it 'has no code or kind for a success' do
      payload = notifications('call.servus') { inner.call }.sole.payload

      expect(payload).to include(code: nil, kind: nil)
    end

    it 'reports the duration in milliseconds' do
      slow = service('Slow') do
        def call
          sleep 0.02
          success({})
        end
      end

      payload = notifications('call.servus') { slow.call }.sole.payload

      expect(payload[:duration_ms]).to be_a(Float).and(be >= 20)
    end

    it 'reports the duration of a call that raised' do
      raising = service('RaisingTimed') { def call = raise(ArgumentError) }

      expect(notifications('call.servus') { raising.call }.sole.payload[:duration_ms]).to be_a(Float)
    end

    it 'renders value objects in args as hashes' do
      point = Data.define(:x, :y)
      taking = service('TakesPoint') do
        def initialize(at:) = @at = at
        def call = success({})
      end

      expect(notifications('call.servus') { taking.call(at: point.new(x: 1, y: 2)) }.sole.payload[:args])
        .to eq({ at: { x: 1, y: 2 } })
    end

    it 'is published even with logging turned off' do
      Servus.config.logging = false

      expect(notifications('call.servus') { inner.call }.size).to eq(1)
    ensure
      Servus.config.logging = true
    end
  end

  describe 'enqueue.servus' do
    before { Servus::Base.extend(Servus::Extensions::Async::Call) }

    it 'reports the service, its args and the job' do
      event = notifications('enqueue.servus') { AsyncEmailService.set(queue: :low).call_async(to: 'ada') }.sole

      expect(event.payload).to include(service: AsyncEmailService, args: { to: 'ada' })
      expect(event.payload[:job]).to be_a(AsyncEmailServiceJob)
    end

    it 'filters args with the configured log filter' do
      Servus.config.log_filter_parameters = %i[token]

      event = notifications('enqueue.servus') { AsyncEmailService.call_async(to: 'ada', token: 't') }.sole

      expect(event.payload[:args]).to eq({ to: 'ada', token: '[FILTERED]' })
    ensure
      Servus.config.log_filter_parameters = []
    end

    it 'wraps the call when the job runs inline', :inline_jobs do
      events = notifications(/\.servus\z/) { AsyncEmailService.call_async(to: 'ada') }

      expect(events.map(&:name)).to eq(%w[call.servus enqueue.servus])
      expect(events.first.payload).to include(service: AsyncEmailService, outcome: :success)
    end
  end

  describe 'emit.servus' do
    it 'reports the event and the payload' do
      event = notifications('emit.servus') { Servus::Events::Bus.send(:emit, :direct, { id: 1 }) }.sole

      expect(event.payload.keys).to eq(%i[payload metadata])
      expect(event.payload[:payload]).to eq({ id: 1 })
      expect(event.payload[:metadata]).to be_a(Servus::Events::Metadata).and(have_attributes(name: :direct))
    end

    it 'is sent inside the call.servus of the emitting service' do
      payload_event
      emitting = service('Emitter') do
        emits :instrumented, on: :success, with: ->(_) { { id: 1 } }

        def call = success({})
      end

      events = notifications(/\A(call|emit)\.servus\z/) { emitting.call }

      expect(events.map(&:name)).to eq(%w[emit.servus call.servus])
    end

    it 'wraps the servus.events notification' do
      events = notifications(/\Aservus\.events\.|\Aemit\.servus\z/) { Servus::Events::Bus.send(:emit, :direct, {}) }

      expect(events.map(&:name)).to eq(%w[servus.events.direct emit.servus])
    end
  end
end
