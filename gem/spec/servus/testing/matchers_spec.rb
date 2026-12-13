# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Testing::Matchers do
  after do
    Servus::Events::Bus.clear
  end

  describe 'emit_event matcher' do
    it 'passes when event is emitted with matching payload' do
      service_class = stub_const(
        'TestService',
        Class.new(Servus::Base) do
          emits :user_created, on: :complete

          def call
            complete({ user_id: 123, email: 'test@example.com' })
          end
        end
      )

      expect { service_class.call }.to emit_event(:user_created).with(hash_including(user_id: 123))
    end

    it 'fails when event is not emitted' do
      service_class = stub_const(
        'TestService',
        Class.new(Servus::Base) do
          def call
            complete({})
          end
        end
      )

      expect do
        expect { service_class.call }.to emit_event(:user_created)
      end.to raise_error(RSpec::Expectations::ExpectationNotMetError, /expected.*:user_created.*to be emitted/)
    end

    it 'fails when payload does not match' do
      service_class = stub_const(
        'TestService',
        Class.new(Servus::Base) do
          emits :user_created, on: :complete

          def call
            complete({ user_id: 999 })
          end
        end
      )

      expect do
        expect { service_class.call }.to emit_event(:user_created).with(hash_including(user_id: 123))
      end.to raise_error(RSpec::Expectations::ExpectationNotMetError)
    end

    describe '.once and .exactly(n).times' do
      let(:service_class) do
        stub_const(
          'TestService',
          Class.new(Servus::Base) do
            emits :user_created, on: :complete

            def call
              complete({ user_id: 123 })
            end
          end
        )
      end

      it 'passes when the event is emitted once' do
        expect { service_class.call }.to emit_event(:user_created).once
      end

      it 'passes when the event is emitted that many times' do
        expect { 2.times { service_class.call } }.to emit_event(:user_created).exactly(2).times
      end

      it 'fails, counting them, when it is emitted more often' do
        expect do
          expect { 2.times { service_class.call } }.to emit_event(:user_created).once
        end.to raise_error(RSpec::Expectations::ExpectationNotMetError, /emitted 1 time, but it was emitted 2 times/)
      end

      it 'counts only the events that match .with' do
        expect do
          service_class.call
          service_class.call
        end.to emit_event(:user_created).with(hash_including(user_id: 123)).exactly(2).times
      end
    end

    describe '.with_metadata' do
      let(:service_class) do
        stub_const(
          'TestService',
          Class.new(Servus::Base) do
            emits :user_created, on: :complete

            def call
              complete({ user_id: 123 })
            end
          end
        )
      end

      it 'passes when the metadata matches' do
        expect { Servus.with_context(actor: 'gid://app/User/1', tenant: 'acme') { service_class.call } }
          .to emit_event(:user_created)
          .with(hash_including(user_id: 123))
          .with_metadata(hash_including(
                           actor: 'gid://app/User/1',
                           service: 'TestService',
                           attributes: { tenant: 'acme' }
                         ))
      end

      it 'fails, showing the metadata, when it does not match' do
        expect do
          expect { service_class.call }.to emit_event(:user_created).with_metadata(hash_including(actor: 'someone'))
        end.to raise_error(RSpec::Expectations::ExpectationNotMetError, /metadata: \{.*"TestService"/)
      end
    end

    it 'passes when any one of several events of that name matches' do
      event = stub_const(
        'UserCreatedEvent',
        Class.new(Servus::Event) do
          event_name :user_created
        end
      )

      expect do
        event.emit({ user_id: 1 })
        event.emit({ user_id: 2 })
      end.to emit_event(:user_created).with({ user_id: 2 })
    end
  end

  describe 'emit_event matcher under not_to' do
    it 'fails the example when an expectation inside the block fails' do
      expect { expect { expect(1).to eq(2) }.not_to emit_event(:anything) }
        .to raise_error(RSpec::Expectations::ExpectationNotMetError, /expected: 2/)
    end
  end

  describe 'call_service matcher under not_to' do
    it 'fails the example when an expectation inside the block fails' do
      service_class = Class.new(Servus::Base)

      expect { expect { expect(1).to eq(2) }.not_to call_service(service_class) }
        .to raise_error(RSpec::Expectations::ExpectationNotMetError, /expected: 2/)
    end
  end

  describe 'call_service matcher' do
    it 'passes when service is called with matching arguments' do
      service_class = Class.new(Servus::Base) do
        class << self
          def call(**args)
            Servus::Response.new(data: args)
          end
        end
      end

      expect { service_class.call(user_id: 123) }.to call_service(service_class).with(user_id: 123)
    end

    it 'runs the service, so the caller gets its response' do
      service_class = Class.new(Servus::Base) do
        class << self
          def call(**args)
            Servus::Response.new(data: args)
          end
        end
      end
      responses = []

      expect { responses << service_class.call(user_id: 123) }
        .to call_service(service_class)
        .and change { responses.map(&:data) }.from([]).to([{ user_id: 123 }])
    end

    it 'passes when async service is called' do
      expect { AsyncEmailService.call_async(user_id: 456) }
        .to call_service(AsyncEmailService).with(user_id: 456).async
    end

    it 'passes when async service is called with scheduling options' do
      expect { AsyncEmailService.set(queue: :low).call_async(user_id: 456) }
        .to call_service(AsyncEmailService).with(user_id: 456).async
    end

    it 'passes negated when the service is not called' do
      expect { nil }.not_to call_service(AsyncEmailService).async
    end

    it 'passes negated when the service is called with other arguments' do
      expect { AsyncEmailService.call_async(user_id: 1) }
        .not_to call_service(AsyncEmailService).with(user_id: 2).async
    end

    it 'fails negated when the service is called, naming the arguments' do
      expect do
        expect { AsyncEmailService.call_async(user_id: 1) }.not_to call_service(AsyncEmailService).async
      end.to raise_error(
        RSpec::Expectations::ExpectationNotMetError,
        /not to receive call_async, but it was called with \{.*user_id.*1\}/
      )
    end

    it 'fails when the service is not called' do
      expect do
        expect { nil }.to call_service(AsyncEmailService).with(user_id: 1).async
      end.to raise_error(
        RSpec::Expectations::ExpectationNotMetError,
        /to receive call_async with .* but it was not called/
      )
    end

    it 'takes argument matchers in with' do
      expect { AsyncEmailService.call_async(user_id: 1, note: 'x') }
        .to call_service(AsyncEmailService).with(hash_including(user_id: 1)).async
    end
  end

  describe 'have_schema matcher' do
    it 'passes when arguments schema is defined' do
      service_class = stub_const(
        'SchemaTestService',
        Class.new(Servus::Base) do
          schema arguments: { type: 'object', properties: { id: { type: 'integer' } } }

          def call = complete({})
        end
      )

      expect(service_class).to have_schema(:arguments)
    end

    it 'fails when no arguments schema is defined' do
      service_class = stub_const(
        'NoSchemaTestService',
        Class.new(Servus::Base) do
          def call = complete({})
        end
      )

      expect(service_class).not_to have_schema(:arguments)
    end

    context 'with only a result schema' do
      let(:service_class) do
        stub_const(
          'ResultSchemaTestService',
          Class.new(Servus::Base) do
            schema result: { type: 'object', properties: { id: { type: 'integer' } } }

            def call = complete({})
          end
        )
      end

      it 'passes for the result schema' do
        expect(service_class).to have_schema(:result)
      end

      it 'fails for the absent arguments schema' do
        expect(service_class).not_to have_schema(:arguments)
      end
    end

    it 'works with payload schemas on event handlers' do
      handler_class = Class.new(Servus::Event) do
        event_name :test_schema_event

        schema payload: {
          type: 'object',
          properties: { user_id: { type: 'integer' } }
        }
      end

      expect(handler_class).to have_schema(:payload)
    end

    it 'fails when no payload schema is defined on event handler' do
      handler_class = Class.new(Servus::Event) do
        event_name :test_no_schema_event
      end

      expect(handler_class).not_to have_schema(:payload)
    end

    it 'fails loudly when a schema references an unregistered fragment' do
      service_class = stub_const(
        'BrokenRefService',
        Class.new(Servus::Base) do
          schema arguments: { '$ref' => '#/nope/$defs/thing' }
        end
      )

      expect { expect(service_class).to have_schema(:arguments) }
        .to raise_error(Servus::Schema::UnknownKeyError)
    end
  end

  describe 'be_completed matcher' do
    it 'passes for a completed response' do
      result = Servus::Response.new(data: { id: 1 })

      expect(result).to be_completed
    end

    it 'fails for a declined response' do
      result = Servus::Response.new(reason: Servus::Codes.build(:'records.invalid', message: 'invalid'))

      expect do
        expect(result).to be_completed
      end.to raise_error(RSpec::Expectations::ExpectationNotMetError, /expected a completed response/)
    end

    it 'fails for non-Response objects' do
      expect do
        expect('not a response').to be_completed
      end.to raise_error(RSpec::Expectations::ExpectationNotMetError, /expected a Servus::Response/)
    end
  end

  describe 'be_declined matcher' do
    def declined_with(...)
      Servus::Response.new(reason: Servus::Codes.build(...))
    end

    def unmet(pattern, &)
      expect(&).to raise_error(RSpec::Expectations::ExpectationNotMetError, pattern)
    end

    let(:declined) { declined_with(:'payments.card.refused', data: { attempts: 2, issuer: 'Iron Bank' }) }

    it 'passes for any declined response without arguments' do
      expect(declined_with(:'records.invalid')).to be_declined
    end

    it 'passes when the name is the reason code' do
      expect(declined).to be_declined(:'payments.card.refused')
    end

    it 'passes when the name is the group directly above the code' do
      expect(declined).to be_declined(:'payments.card')
    end

    it 'passes when the name is a top-level group above the code' do
      expect(declined).to be_declined(:payments)
    end

    it 'passes when kind: is the reason kind' do
      expect(declined).to be_declined(kind: :payment_required)
    end

    it 'fails when the name is another code or group' do
      unmet(/matching :account_frozen, got code :"payments.card.refused" \(kind :payment_required\)/) do
        expect(declined).to be_declined(:account_frozen)
      end
    end

    it 'fails when kind: is another kind' do
      unmet(/expected a decline of kind :not_found, got code :"payments.card.refused"/) do
        expect(declined).to be_declined(kind: :not_found)
      end
    end

    it 'raises for a name that is not in the catalog' do
      expect { expect(declined).to be_declined(:'payments.car') }
        .to raise_error(Servus::Codes::UnknownCodeError)
    end

    it 'fails for a completed response' do
      unmet(/expected a declined response/) { expect(Servus::Response.new(data: {})).to be_declined }
    end

    it 'fails for non-Response objects' do
      unmet(/expected a Servus::Response, got String/) { expect('not a response').to be_declined }
    end

    it 'supports with_message chain' do
      expect(declined).to be_declined(:'payments.card.refused').with_message('Card refused')
    end

    it 'fails when message does not match' do
      unmet(/expected reason message "Wrong message", got "Card refused"/) do
        expect(declined).to be_declined.with_message('Wrong message')
      end
    end

    it 'supports with_data chain with an exact hash' do
      expect(declined).to be_declined.with_data(attempts: 2, issuer: 'Iron Bank')
    end

    it 'supports with_data chain with a matcher' do
      expect(declined).to be_declined.with_data(a_hash_including(attempts: 2))
    end

    it 'fails when data does not match' do
      unmet(/expected reason data/) { expect(declined).to be_declined.with_data(attempts: 3) }
    end
  end

  describe 'raise_service_error matcher' do
    def raise_error_for(code)
      raise Servus::Error.for(Servus::Response.new(reason: Servus::Codes.build(code)))
    end

    it 'passes when an error is raised' do
      expect { raise_error_for(:account_frozen) }.to raise_service_error
    end

    it 'passes when the error matches the code' do
      expect { raise_error_for(:'payments.card.refused') }.to raise_service_error(:'payments.card.refused')
    end

    it 'passes when the error matches a group above the code' do
      expect { raise_error_for(:'payments.card.refused') }.to raise_service_error(:payments)
    end

    it 'passes when the error matches kind:' do
      expect { raise_error_for(:'payments.card.refused') }.to raise_service_error(kind: :payment_required)
    end

    it 'fails when another error is raised, and says which' do
      expect { expect { raise_error_for(:account_frozen) }.to raise_service_error(:'treasury.account_not_found') }
        .to raise_error(
          RSpec::Expectations::ExpectationNotMetError,
          /matching :"treasury.account_not_found".*:account_frozen \(kind :conflict\) was raised/
        )
    end

    it 'fails when an error of another kind is raised' do
      expect { expect { raise_error_for(:account_frozen) }.to raise_service_error(kind: :not_found) }
        .to raise_error(RSpec::Expectations::ExpectationNotMetError, /of kind :not_found/)
    end

    it 'fails when nothing is raised' do
      expect { expect { nil }.to raise_service_error }
        .to raise_error(RSpec::Expectations::ExpectationNotMetError, /nothing was raised/)
    end
  end
end
