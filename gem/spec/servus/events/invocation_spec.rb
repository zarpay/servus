# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Events::Invocation do
  let(:service_class) do
    Class.new(Servus::Base) do
      class << self
        attr_reader :called_with, :async_called_with, :scheduled_with

        def call(**args)
          @called_with = args
          Servus::Response.new(data: args)
        end

        def set(**options)
          @scheduled_with = options
          self
        end

        def call_async(**args)
          @async_called_with = args
        end
      end
    end
  end

  def invocation(params: { user_id: 123 }, options: {})
    described_class.new(service: service_class, params: params, options: options)
  end

  describe '#enqueue' do
    # Enqueues an invocation with the options given, and returns what the
    # service was asked to run and how it was scheduled.
    def enqueue(**options)
      invocation(options: options).enqueue
      { async: service_class.async_called_with, scheduling: service_class.scheduled_with }
    end

    it 'enqueues the service' do
      expect(enqueue).to eq(async: { user_id: 123 }, scheduling: {})
    end

    # Sync invocation is gone entirely — there is no option that brings it back.
    it 'never calls the service inline' do
      invocation.enqueue

      expect(service_class.called_with).to be_nil
    end

    it 'passes the queue option through' do
      expect(enqueue(queue: :mailers)).to eq(async: { user_id: 123 }, scheduling: { queue: :mailers })
    end

    it 'passes the wait option through' do
      expect(enqueue(wait: 300)).to eq(async: { user_id: 123 }, scheduling: { wait: 300 })
    end

    it 'passes the priority option through' do
      expect(enqueue(priority: 10)).to eq(async: { user_id: 123 }, scheduling: { priority: 10 })
    end

    it 'passes multiple scheduling options through' do
      expect(enqueue(queue: :critical, wait: 600, priority: 5))
        .to eq(async: { user_id: 123 }, scheduling: { queue: :critical, wait: 600, priority: 5 })
    end

    it 'refuses an option that is not a scheduling option' do
      expect { invocation(options: { job_options: { priority: 1 } }) }
        .to raise_error(ArgumentError, /unknown scheduling option :job_options/)
    end

    context 'when the service cannot be enqueued' do
      let(:service_class) { Class.new(Servus::Base) }

      before { allow(service_class).to receive(:respond_to?).with(:call_async).and_return(false) }

      # Without ActiveJob this used to be a bare NoMethodError raised from inside
      # the emitting service's after_call.
      it 'raises naming the service and what to do' do
        expect { invocation.enqueue }
          .to raise_error(
            Servus::Events::Errors::AsyncBackendMissingError,
            a_string_including('ActiveJob is not loaded', 'Require active_job')
          )
      end
    end
  end

  describe '#key' do
    it 'is the same for identical service and params' do
      expect(invocation(params: { user_id: 1 }).key).to eq(invocation(params: { user_id: 1 }).key)
    end

    it 'differs when params differ' do
      expect(invocation(params: { user_id: 1 }).key).not_to eq(invocation(params: { user_id: 2 }).key)
    end

    it 'excludes options from the key' do
      a = invocation(params: { user_id: 1 }, options: {})
      b = invocation(params: { user_id: 1 }, options: { queue: :low, priority: 5 })

      expect(a.key).to eq(b.key)
    end
  end
end
