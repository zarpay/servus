# frozen_string_literal: true

require 'spec_helper'
require 'servus/extensions/async'
require 'spec_support/memory_database'

RSpec.describe Servus::Support::Instrumentation do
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
    stub_const(
      'InstrumentedEvent',
      Class.new(Servus::Event) do
        event_name :instrumented

        schema payload: { type: 'object', required: ['id'], properties: { id: { type: 'integer' } } }
      end
    )
  end

  after { Servus::Events::Bus.clear }

  describe 'call.servus' do
    it 'reports a completion with the service, its args and the response' do
      greeter = service('Greeter') do
        schema arguments: {
          type: 'object',
          required: %w[name],
          properties: {
            name: { type: 'string' }
          }
        }

        def call = complete({ greeting: "Hi #{name}" })
      end

      event = notifications('call.servus') { greeter.call(name: 'Ada') }.sole

      expect(event.payload).to include(
        service: greeter,
        args: { name: 'Ada' },
        outcome: :complete,
        response: an_object_having_attributes(data: { greeting: 'Hi Ada' })
      )
    end

    it 'reports a declined response as :decline' do
      declining = service('Declining') { def call = decline(:'records.invalid', message: 'nope') }

      event = notifications('call.servus') { declining.call }.sole

      expect(event.payload).to include(
        outcome: :decline,
        response: an_object_having_attributes(reason: an_object_having_attributes(message: 'nope'))
      )
    end

    it 'reports decline as :decline' do
      declining = service('DecliningCall') { def call = decline(:'records.invalid', message: 'nope') }

      expect(notifications('call.servus') { declining.call }.sole.payload).to include(outcome: :decline)
    end

    it 'reports a guard that did not pass as a :decline' do
      stub_const('FrozenGuard', Class.new(Servus::Guard) { def verify = decline(:account_frozen) })
      guarded = service('Guarded') do
        def call
          FrozenGuard.enforce!
          complete({})
        end
      end

      event = notifications('call.servus') { guarded.call }.sole

      expect(event.payload).to include(
        outcome: :decline,
        response: an_object_having_attributes(reason: an_object_having_attributes(code: :account_frozen))
      )
    end

    it 'reports arguments that fail their schema as an InvalidArgumentsError' do
      strict = service('StrictArguments') do
        schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }

        def call = complete({})
      end

      event = notifications('call.servus') { strict.call(id: 'x') }.sole

      expect(event.payload).to include(outcome: :exception, exception_object: a_kind_of(Servus::InvalidArgumentsError))
    end

    it 'reports a result that fails its schema as an InvalidResultError' do
      strict = service('StrictResult') do
        schema result: { type: 'object', required: ['id'] }

        def call = complete({})
      end

      event = notifications('call.servus') { strict.call }.sole

      expect(event.payload).to include(outcome: :exception, exception_object: a_kind_of(Servus::InvalidResultError))
    end

    it 'reports an emitted event payload that fails its schema as an InvalidEventError' do
      payload_event
      emitting = service('BadEmitter') do
        emits :instrumented, on: :complete, with: ->(_) { { id: 'x' } }

        def call = complete({})
      end

      event = notifications('call.servus') { emitting.call }.sole

      expect(event.payload).to include(outcome: :exception, exception_object: a_kind_of(Servus::InvalidEventError))
    end

    it 'reports an event emitted from the body with a payload that fails its schema as an InvalidEventError' do
      event_class = payload_event
      emitting    = service('BodyEmitter') do
        define_method(:call) do
          event_class.emit({ id: 'x' })
          complete({})
        end
      end

      event = notifications('call.servus') { emitting.call }.sole

      expect(event.payload).to include(outcome: :exception, exception_object: a_kind_of(Servus::InvalidEventError))
    end

    context 'when the call raises any other error' do
      let(:payload) do
        raising = service('Raising') { def call = raise(ArgumentError, 'boom') }

        notifications('call.servus') { raising.call }.sole.payload
      end

      it 'reports it as :exception with the error' do
        expect(payload).to include(outcome: :exception, exception_object: a_kind_of(ArgumentError))
      end

      it 'carries no response' do
        expect(payload).not_to have_key(:response)
      end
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

    context 'when rescue_from handles the raised exception' do
      let(:payload) do
        rescued = service('Rescued') do
          rescue_from ArgumentError, use: :'ledger.unbalanced'

          def call = raise(ArgumentError, 'boom')
        end

        notifications('call.servus') { rescued.call }.sole.payload
      end

      it 'reports the decline the caller gets' do
        expect(payload).to include(
          outcome: :decline,
          response: an_object_having_attributes(
            reason: an_object_having_attributes(
              kind: :internal,
              cause: an_object_having_attributes(message: 'boom')
            )
          )
        )
      end

      it 'carries no exception object' do
        expect(payload).not_to have_key(:exception_object)
      end
    end

    # rescue_from answers what the service's own code raises. Arguments that
    # break the schema are the caller's mistake, and still raise.
    context 'with invalid arguments and a rescue_from for them' do
      let(:rescued) do
        service('RescuedValidation') do
          schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }
          rescue_from Servus::ValidationError, use: :'records.invalid'

          def call = complete({})
        end
      end

      it 'still raises to the caller' do
        expect { rescued.call(id: 'x') }.to raise_error(Servus::InvalidArgumentsError)
      end

      it 'reports them as :exception' do
        expect(notifications('call.servus') { rescued.call(id: 'x') }.sole.payload).to include(
          outcome: :exception,
          exception_object: a_kind_of(Servus::InvalidArgumentsError)
        )
      end
    end

    it 'filters args with the configured log filter' do
      Servus.config.log_filter_parameters = %i[password]
      login                               = service('Login') do
        schema arguments: {
          type: 'object',
          properties: {
            user: { type: 'string' },
            password: { type: 'string' }
          }
        }

        def call = complete({})
      end

      event = notifications('call.servus') { login.call(user: 'ada', password: 'secret') }.sole

      expect(event.payload[:args]).to eq({ user: 'ada', password: '[FILTERED]' })
    ensure
      Servus.config.log_filter_parameters = []
    end

    it 'reports a nested call before the call around it, each with its own outcome' do
      strict = service('StrictInner') do
        schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }

        def call = complete({})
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
      inner = service('CountedInner') { def call = complete(n: ActiveRecord::Base.connection.select_value('SELECT 1')) }
      outer = service('CountedOuter') do
        define_method(:call) do
          ActiveRecord::Base.connection.select_value('SELECT 1')
          complete(n: inner.call.data[:n])
        end
      end

      events = notifications('call.servus') { outer.call }

      expect(events.map(&:payload)).to match(
        [
          include(db_queries: 1),
          include(db_queries: 2, db_cached_queries: 0, db_runtime_ms: a_value >= 0)
        ]
      )
    end

    it 'reads the counters from the registry itself, where Rails 8.0 keeps them' do
      counters = Struct.new(:queries_count, :cached_queries_count, :sql_runtime).new(0, 0, 0.0)
      stub_const('ActiveRecord::RuntimeRegistry', counters)
      counted = service('CountedOnRails80') do
        define_method(:call) do
          counters.queries_count += 3
          complete({})
        end
      end

      event = notifications('call.servus') { counted.call }.sole

      expect(event.payload).to include(db_queries: 3, db_cached_queries: 0, db_runtime_ms: 0.0)
    end

    let(:uuid) { /\A[0-9a-f-]{36}\z/ }

    let(:inner) { service('InnerCall') { def call = complete({}) } }
    let(:outer) do
      called = inner
      service('OuterCall') do
        define_method(:call) do
          called.call
          complete({})
        end
      end
    end

    it 'carries the id and correlation id the service runs with' do
      seen  = nil
      probe = service('Probe') do
        define_method(:call) do
          seen = Servus.context
          complete({})
        end
      end

      payload = notifications('call.servus') { probe.call }.sole.payload

      expect(payload).to include(
        id: a_string_matching(uuid).and(eq(seen.causation_id)),
        correlation_id: seen.correlation_id,
        causation_id: nil
      )
    end

    context 'with a nested call' do
      let(:payloads) { notifications('call.servus') { outer.call }.map(&:payload) }

      it 'names the call it was made in, sharing its correlation' do
        inner_payload, outer_payload = payloads

        expect(inner_payload).to include(
          causation_id: outer_payload[:id],
          correlation_id: outer_payload[:correlation_id]
        )
      end

      it 'gives it an id of its own' do
        inner_payload, outer_payload = payloads

        expect(inner_payload[:id]).not_to eq(outer_payload[:id])
      end
    end

    it 'gives separate top-level calls separate correlations' do
      events = notifications('call.servus') { 2.times { inner.call } }

      expect(events.map { |event| event.payload[:correlation_id] }.uniq.size).to eq(2)
    end

    it 'carries the code and kind of a decline' do
      declining = service('KindDeclining') { def call = decline(:account_frozen) }

      payload = notifications('call.servus') { declining.call }.sole.payload

      expect(payload).to include(outcome: :decline, code: :account_frozen, kind: :conflict)
    end

    it 'has no code or kind for a completion' do
      payload = notifications('call.servus') { inner.call }.sole.payload

      expect(payload).to include(code: nil, kind: nil)
    end

    it 'reports the duration in milliseconds' do
      slow = service('Slow') do
        def call
          sleep 0.02
          complete({})
        end
      end

      payload = notifications('call.servus') { slow.call }.sole.payload

      expect(payload[:duration_ms]).to be_a(Float).and(be >= 20)
    end

    it 'reports the duration of a call that raised' do
      raising = service('RaisingTimed') { def call = raise(ArgumentError) }

      expect(notifications('call.servus') { raising.call }.sole.payload[:duration_ms]).to be_a(Float)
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

      expect(event.payload).to include(
        service: AsyncEmailService,
        args: { to: 'ada' },
        job: a_kind_of(AsyncEmailServiceJob)
      )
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

      expect(events).to match(
        [
          an_object_having_attributes(
            name: 'call.servus',
            payload: include(service: AsyncEmailService, outcome: :complete)
          ),
          an_object_having_attributes(name: 'enqueue.servus')
        ]
      )
    end
  end

  describe 'emit.servus' do
    it 'reports the event and the payload' do
      event = notifications('emit.servus') { Servus::Events::Bus.send(:emit, :direct, { id: 1 }) }.sole

      expect(event.payload).to match(
        id: 1,
        metadata: a_kind_of(Servus::Events::Metadata).and(an_object_having_attributes(name: :direct))
      )
    end

    it 'is sent inside the call.servus of the emitting service' do
      payload_event
      emitting = service('Emitter') do
        emits :instrumented, on: :complete, with: ->(_) { { id: 1 } }

        def call = complete({})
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
