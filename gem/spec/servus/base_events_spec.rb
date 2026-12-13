# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Base, 'event emission' do
  before do
    stub_const('EventTestHelpers::NoopService', Class.new(Servus::Base) { def call = complete({}) })
  end

  after do
    Servus::Events::Bus.clear
  end

  describe '.emits' do
    it 'declares an event to emit on complete' do
      service_class = Class.new(Servus::Base) do
        emits :user_created, on: :complete

        def call
          complete({ user_id: 123 })
        end
      end

      emissions = service_class.event_emissions[:complete]
      expect(emissions).to include(
        hash_including(event_name: :user_created)
      )
    end

    it 'declares an event to emit on decline' do
      service_class = Class.new(Servus::Base) do
        emits :user_declined, on: :decline

        def call
          decline(:account_frozen)
        end
      end

      emissions = service_class.event_emissions[:decline]
      expect(emissions).to include(
        hash_including(event_name: :user_declined)
      )
    end

    it 'declares an event to emit on error! (only explicit error)' do
      service_class = Class.new(Servus::Base) do
        emits :user_error, on: :error!

        def call
          error!(:'ledger.unbalanced', message: 'Something really bad happened')
        end
      end

      emissions = service_class.event_emissions[:error!]
      expect(emissions).to include(
        hash_including(event_name: :user_error)
      )
    end

    it 'supports custom payload builder with :with option' do
      service_class = Class.new(Servus::Base) do
        emits :user_created, on: :complete, with: :custom_payload

        def call
          complete({ user_id: 123 })
        end

        private

        def custom_payload(result)
          { id: result.data[:user_id] }
        end
      end

      emissions = service_class.event_emissions[:complete]
      expect(emissions).to include(
        hash_including(
          event_name: :user_created,
          payload_builder: :custom_payload
        )
      )
    end

    it 'supports custom payload builder with block' do
      service_class = Class.new(Servus::Base) do
        emits :user_created, on: :complete do |result|
          { id: result.data[:user_id] }
        end

        def call
          complete({ user_id: 123 })
        end

        private

        def custom_payload(result)
          { id: result.data[:user_id] }
        end
      end

      emissions = service_class.event_emissions[:complete]
      expect(emissions).to include(
        hash_including(
          event_name: :user_created,
          payload_builder: a_kind_of(Proc)
        )
      )
    end
  end

  describe 'event payload validation via emits DSL' do
    it 'validates payload against handler schema when emitting via emits DSL' do
      stub_const(
        'ValidatedHandler',
        Class.new(Servus::Event) do
          event_name :validated_event

          schema payload: {
            type: 'object',
            required: ['user_id'],
            properties: {
              user_id: { type: 'integer' }
            }
          }

          enqueue EventTestHelpers::NoopService do |_payload|
            {}
          end
        end
      )

      service_class = stub_const(
        'ValidatedEmitService',
        Class.new(Servus::Base) do
          emits :validated_event, on: :complete

          def call
            complete({ user_id: 'not_an_integer' })
          end
        end
      )

      expect do
        service_class.call
      end.to raise_error(Servus::ValidationError, /user_id/)
    end

    it 'does not raise when payload matches handler schema' do
      stub_const(
        'ValidHandler',
        Class.new(Servus::Event) do
          event_name :valid_event

          schema payload: {
            type: 'object',
            required: ['user_id'],
            properties: {
              user_id: { type: 'integer' }
            }
          }

          enqueue EventTestHelpers::NoopService do |_payload|
            {}
          end
        end
      )

      service_class = stub_const(
        'ValidEmitService',
        Class.new(Servus::Base) do
          emits :valid_event, on: :complete

          def call
            complete({ user_id: 123 })
          end
        end
      )

      result = service_class.call
      expect(result).to be_completed
    end

    it 'skips validation when handler has no payload schema' do
      stub_const(
        'NoSchemaHandler',
        Class.new(Servus::Event) do
          event_name :unvalidated_event

          enqueue EventTestHelpers::NoopService do |_payload|
            {}
          end
        end
      )

      service_class = stub_const(
        'UnvalidatedEmitService',
        Class.new(Servus::Base) do
          emits :unvalidated_event, on: :complete

          def call
            complete({ anything: 'goes' })
          end
        end
      )

      result = service_class.call
      expect(result).to be_completed
    end
  end

  describe 'event emission logging' do
    let(:logger) { instance_spy(Logger) }

    before { Servus.config.logger = logger }
    after { Servus.config.logger = nil }

    it 'logs the emitted event with its id and payload' do
      service_class = stub_const(
        'LoggedEventService',
        Class.new(Servus::Base) do
          emits :logged_event, on: :complete

          def call
            complete({ user_id: 123 })
          end
        end
      )

      service_class.call

      expect(logger).to have_received(:info)
        .with(/\A\[[0-9a-f-]{36}\] Event :logged_event \([\d.]+ms\) #{Regexp.escape({ user_id: 123 }.inspect)}\z/)
    end
  end

  describe 'conditional event emission' do
    describe 'if: condition' do
      it 'emits when the lambda returns truthy' do
        service_class = stub_const(
          'IfLambdaTruthyService',
          Class.new(Servus::Base) do
            emits :conditional_event, on: :complete, if: ->(result) { result.data[:amount] > 100 }

            def call
              complete({ amount: 150 })
            end
          end
        )

        expect { service_class.call }.to emit_event(:conditional_event)
      end

      it 'does not emit when the lambda returns falsy' do
        service_class = stub_const(
          'IfLambdaFalsyService',
          Class.new(Servus::Base) do
            emits :conditional_event, on: :complete, if: ->(result) { result.data[:amount] > 100 }

            def call
              complete({ amount: 50 })
            end
          end
        )

        expect { service_class.call }.not_to emit_event(:conditional_event)
      end

      it 'emits when the method reference returns truthy' do
        service_class = stub_const(
          'IfMethodTruthyService',
          Class.new(Servus::Base) do
            emits :conditional_event, on: :complete, if: :large_amount?

            def call
              complete({ amount: 150 })
            end

            private

            def large_amount?(result)
              result.data[:amount] > 100
            end
          end
        )

        expect { service_class.call }.to emit_event(:conditional_event)
      end

      it 'does not emit when the method reference returns falsy' do
        service_class = stub_const(
          'IfMethodFalsyService',
          Class.new(Servus::Base) do
            emits :conditional_event, on: :complete, if: :large_amount?

            def call
              complete({ amount: 50 })
            end

            private

            def large_amount?(result)
              result.data[:amount] > 100
            end
          end
        )

        expect { service_class.call }.not_to emit_event(:conditional_event)
      end
    end

    describe 'unless: condition' do
      it 'does not emit when the lambda returns truthy' do
        service_class = stub_const(
          'UnlessLambdaTruthyService',
          Class.new(Servus::Base) do
            emits :conditional_event, on: :complete, unless: ->(result) { result.data[:internal] }

            def call
              complete({ internal: true })
            end
          end
        )

        expect { service_class.call }.not_to emit_event(:conditional_event)
      end

      it 'emits when the lambda returns falsy' do
        service_class = stub_const(
          'UnlessLambdaFalsyService',
          Class.new(Servus::Base) do
            emits :conditional_event, on: :complete, unless: ->(result) { result.data[:internal] }

            def call
              complete({ internal: false })
            end
          end
        )

        expect { service_class.call }.to emit_event(:conditional_event)
      end

      it 'does not emit when the method reference returns truthy' do
        service_class = stub_const(
          'UnlessMethodTruthyService',
          Class.new(Servus::Base) do
            emits :conditional_event, on: :complete, unless: :internal_transfer?

            def call
              complete({ internal: true })
            end

            private

            def internal_transfer?(result)
              result.data[:internal]
            end
          end
        )

        expect { service_class.call }.not_to emit_event(:conditional_event)
      end

      it 'emits when the method reference returns falsy' do
        service_class = stub_const(
          'UnlessMethodFalsyService',
          Class.new(Servus::Base) do
            emits :conditional_event, on: :complete, unless: :internal_transfer?

            def call
              complete({ internal: false })
            end

            private

            def internal_transfer?(result)
              result.data[:internal]
            end
          end
        )

        expect { service_class.call }.to emit_event(:conditional_event)
      end
    end

    describe 'combining if: and unless:' do
      it 'emits when both conditions pass' do
        service_class = stub_const(
          'BothConditionsPassService',
          Class.new(Servus::Base) do
            emits :conditional_event,
                  on: :complete,
                  if: ->(result) { result.data[:amount] > 50 },
                  unless: ->(result) { result.data[:internal] }

            def call
              complete({ amount: 150, internal: false })
            end
          end
        )

        expect { service_class.call }.to emit_event(:conditional_event)
      end

      it 'does not emit when if: passes but unless: blocks' do
        service_class = stub_const(
          'UnlessBlocksService',
          Class.new(Servus::Base) do
            emits :conditional_event,
                  on: :complete,
                  if: ->(result) { result.data[:amount] > 50 },
                  unless: ->(result) { result.data[:internal] }

            def call
              complete({ amount: 150, internal: true })
            end
          end
        )

        expect { service_class.call }.not_to emit_event(:conditional_event)
      end

      it 'does not emit when unless: passes but if: blocks' do
        service_class = stub_const(
          'IfBlocksService',
          Class.new(Servus::Base) do
            emits :conditional_event,
                  on: :complete,
                  if: ->(result) { result.data[:amount] > 50 },
                  unless: ->(result) { result.data[:internal] }

            def call
              complete({ amount: 10, internal: false })
            end
          end
        )

        expect { service_class.call }.not_to emit_event(:conditional_event)
      end
    end

    it 'always emits when no condition is given' do
      service_class = stub_const(
        'UnconditionalEmitService',
        Class.new(Servus::Base) do
          emits :unconditional_event, on: :complete

          def call
            complete({ data: 'anything' })
          end
        end
      )

      expect { service_class.call }.to emit_event(:unconditional_event)
    end

    it 'still builds payload correctly when condition passes' do
      service_class = stub_const(
        'ConditionalPayloadService',
        Class.new(Servus::Base) do
          emits :conditional_event,
                on: :complete,
                if: ->(result) { result.data[:amount] > 100 }

          def call
            complete({ amount: 150, label: 'large' })
          end
        end
      )

      expect { service_class.call }
        .to emit_event(:conditional_event)
        .with(hash_including(amount: 150, label: 'large'))
    end

    context 'instance variable access in procs (regression: instance_exec binding)' do
      context 'when a condition proc reads an instance variable set from its arguments' do
        let(:service_class) do
          stub_const(
            'IvarConditionService',
            Class.new(Servus::Base) do
              emits :ivar_event, on: :complete, unless: ->(_result) { @suppress }

              schema arguments: {
                type: 'object',
                properties: {
                  suppress: { type: 'boolean', default: false }
                }
              }

              def call
                complete({})
              end
            end
          )
        end

        it 'emits when the instance variable lets it' do
          expect { service_class.call(suppress: false) }.to emit_event(:ivar_event)
        end

        it 'does not emit when the instance variable suppresses it' do
          expect { service_class.call(suppress: true) }.not_to emit_event(:ivar_event)
        end
      end

      it 'payload builder block can read an instance variable set from its arguments' do
        service_class = stub_const(
          'IvarPayloadService',
          Class.new(Servus::Base) do
            emits :ivar_payload_event, on: :complete do |_result|
              { label: @label }
            end

            schema arguments: {
              type: 'object',
              required: %w[label],
              properties: {
                label: { type: 'string' }
              }
            }

            def call
              complete({})
            end
          end
        )

        expect { service_class.call(label: 'vip') }
          .to emit_event(:ivar_payload_event)
          .with(hash_including(label: 'vip'))
      end
    end
  end

  describe 'automatic event emission' do
    it 'emits events on complete' do
      service_class = stub_const(
        'TestEventEmissionService',
        Class.new(Servus::Base) do
          emits :completion_emission, on: :complete

          schema arguments: {
            type: 'object',
            required: %w[user_id],
            properties: {
              user_id: { type: 'integer' }
            }
          }

          def call
            complete({ user_id: user_id, email: 'test@example.com' })
          end
        end
      )

      expect { service_class.call(user_id: 123) }
        .to emit_event(:completion_emission)
        .with(hash_including(user_id: 123, email: 'test@example.com'))
    end

    it "enqueues a reaction with the call's data when its enqueue has no block" do
      reaction = stub_const(
        'TestReactionService',
        Class.new(Servus::Base) do
          schema arguments: { type: 'object', properties: { user_id: { type: 'integer' } } }

          def call = complete({})
        end
      )
      stub_const('CompletionReactedEvent', Class.new(Servus::Event) { enqueue reaction }).ensure_registered!
      service_class = stub_const(
        'TestReactingService',
        Class.new(Servus::Base) do
          emits :completion_reacted_event, on: :complete

          def call = complete({ user_id: 123 })
        end
      )

      expect { service_class.call }.to call_service(reaction).with(user_id: 123).async
    end

    it 'emits events on decline' do
      service_class = stub_const(
        'TestDeclineService',
        Class.new(Servus::Base) do
          emits :decline_emission, on: :decline

          def call
            decline(:'treasury.account_not_found', message: 'User not found')
          end
        end
      )

      expect { service_class.call }
        .to emit_event(:decline_emission)
    end

    it 'emits events with custom payload builder' do
      service_class = stub_const(
        'TestCustomPayloadService',
        Class.new(Servus::Base) do
          emits :custom_payload_emission, on: :complete, with: :custom_payload

          schema arguments: {
            type: 'object',
            required: %w[user_id],
            properties: {
              user_id: { type: 'integer' }
            }
          }

          def call
            complete({ user_id: user_id, email: 'test@example.com' })
          end

          private

          def custom_payload(result)
            { id: result.data[:user_id] }
          end
        end
      )

      expect { service_class.call(user_id: 456) }
        .to emit_event(:custom_payload_emission)
        .with(hash_including(id: 456))
    end

    it 'emits multiple events for the same trigger' do
      service_class = stub_const(
        'TestMultipleEventsService',
        Class.new(Servus::Base) do
          emits :multi_event_one, on: :complete
          emits :multi_event_two, on: :complete

          def call
            complete({ data: 'test' })
          end
        end
      )

      emitted      = []
      subscription = Servus::Events::Bus.subscribe_all do |event_name, _payload, **|
        emitted << event_name
      end

      service_class.call

      ActiveSupport::Notifications.unsubscribe(subscription)

      expect(emitted).to include(:multi_event_one, :multi_event_two)
    end

    it 'emits events on explicit error!' do
      service_class = stub_const(
        'TestErrorService',
        Class.new(Servus::Base) do
          emits :critical_error_emission, on: :error!

          def call
            error!(:'ledger.unbalanced', message: 'System broken')
          end
        end
      )

      emitted      = []
      subscription = Servus::Events::Bus.subscribe_all do |event_name, _payload, **|
        emitted << event_name
      end

      begin
        service_class.call
      rescue StandardError
        nil
      end

      ActiveSupport::Notifications.unsubscribe(subscription)

      expect(emitted).to include(:critical_error_emission)
    end
  end
end
