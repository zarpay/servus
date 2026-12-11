# frozen_string_literal: true

require 'spec_helper'

require 'servus/extensions/async'

RSpec.describe Servus::Extensions::Async::Call, '.call_async', type: :job do
  # Make sure the extension is loaded and applied.
  before { Servus::Base.extend(Servus::Extensions::Async::Call) }

  let(:job_class) { AsyncEmailService.servus_job_class }

  it 'responds to .call_async' do
    expect(AsyncEmailService).to respond_to(:call_async)
  end

  it 'generates a named sibling job class' do
    expect(AsyncEmailService.servus_job_class).to eq(AsyncEmailServiceJob)
  end

  it 'binds the generated job to the service' do
    expect(AsyncEmailServiceJob.servus_service).to eq(AsyncEmailService)
  end

  it 'builds the generated job on Async::Job' do
    expect(AsyncEmailServiceJob.ancestors).to include(Servus::Extensions::Async::Job)
  end

  it 'names the job so a worker can resolve it from the serialized string' do
    job = AsyncNamespace::DeliverService.servus_job_class

    expect('AsyncNamespace::DeliverServiceJob'.constantize).to eq(job)
  end

  context 'when a named service class is defined' do
    before do
      stub_const('EagerlyDefined', Module.new)
      # String eval so the `class` keyword nests under EagerlyDefined and the
      # subclass has its name at `inherited` time (the production eager-load path).
      EagerlyDefined.module_eval('class Service < AsyncFixtureService; end', __FILE__, __LINE__)
    end

    it 'eagerly defines the job constant beside the service' do
      expect(EagerlyDefined.const_defined?(:ServiceJob, false)).to be(true)
    end

    it 'binds the eagerly generated job to the service' do
      expect(EagerlyDefined::ServiceJob.servus_service).to eq(EagerlyDefined::Service)
    end
  end

  it 'enqueues the service’s named job with the service arguments' do
    allow(job_class).to receive(:perform_later).and_call_original

    AsyncEmailService.call_async(
      foo: 'bar',
      baz: 123
    )

    expect(job_class).to have_received(:perform_later).with(
      foo: 'bar',
      baz: 123
    )
  end

  it 'schedules one call with the options given to set' do
    allow(job_class).to receive(:set).and_call_original

    AsyncEmailService.set(queue: :low_priority, priority: 10).call_async(foo: 'a', bar: 'b')

    expect(job_class).to have_received(:set).with(queue: :low_priority, priority: 10)
  end

  context 'with a scheduling-sounding keyword given to call_async' do
    before do
      allow(job_class).to receive(:set)
      allow(job_class).to receive(:perform_later).and_call_original

      AsyncEmailService.call_async(foo: 'X', queue: 'a field of the service')
    end

    it 'does not schedule by it' do
      expect(job_class).not_to have_received(:set)
    end

    it 'passes every keyword to the service' do
      expect(job_class).to have_received(:perform_later).with(foo: 'X', queue: 'a field of the service').once
    end
  end

  it 'passes only the service arguments to the job after set' do
    allow(job_class).to receive(:set).and_return(job_class)
    allow(job_class).to receive(:perform_later).and_call_original

    AsyncEmailService.set(wait: 5.minutes).call_async(foo: 'X', bar: 'Y')

    expect(job_class).to have_received(:perform_later).with(foo: 'X', bar: 'Y').once
  end

  it 'refuses an option set does not schedule by' do
    expect { AsyncEmailService.set(job_options: { debug: true }) }
      .to raise_error(ArgumentError, /unknown scheduling option :job_options/)
  end

  it 'raises JobEnqueueError if job enqueueing fails' do
    allow(job_class).to receive(:perform_later).and_raise(ActiveJob::EnqueueError, 'Simulated failure')

    expect do
      AsyncEmailService.call_async(test: 'data')
    end.to raise_error(Servus::Extensions::Async::Errors::JobEnqueueError, /Failed to enqueue async job/)
  end

  # With the :inline and :test adapters, perform_later runs the service — so a
  # service's own exception surfaces here. Wrapping it as an enqueue failure would
  # blame the wrong layer and hide the real cause.
  it 'lets a service error through rather than reporting an enqueue failure' do
    allow(job_class).to receive(:perform_later)
      .and_raise(Servus::ValidationError, 'Invalid arguments')

    expect do
      AsyncEmailService.call_async(test: 'data')
    end.to raise_error(Servus::ValidationError, /Invalid arguments/)
  end

  it 'lets an event error through as well' do
    allow(job_class).to receive(:perform_later)
      .and_raise(Servus::Extensions::Async::Errors::AnonymousServiceError, 'anonymous')

    expect do
      AsyncEmailService.call_async(test: 'data')
    end.to raise_error(Servus::Extensions::Async::Errors::AnonymousServiceError)
  end

  describe 'a job constant the application already owns' do
    # Foo alongside a hand-written FooJob is ordinary Rails. Overwriting it left the
    # app's job reachable by name but stripped of its own constants and methods, and
    # said nothing.
    context 'when a service is defined beside it' do
      let(:app_job) { Class.new(ActiveJob::Base) }

      before do
        stub_const('OwnedJobNamespace', Module.new)
        OwnedJobNamespace.const_set(:ServiceJob, app_job)

        allow(Servus::Support::Logger).to receive(:log_job_class_conflict)

        OwnedJobNamespace.module_eval('class Service < AsyncFixtureService; end', __FILE__, __LINE__)
      end

      it 'leaves the application class in place' do
        expect(OwnedJobNamespace::ServiceJob).to equal(app_job)
      end

      it 'warns about the conflict' do
        expect(Servus::Support::Logger)
          .to have_received(:log_job_class_conflict)
          .with(OwnedJobNamespace::Service, 'OwnedJobNamespace::ServiceJob')
      end

      it 'still builds an unnamed job class bound to the service, so the service keeps working' do
        expect(OwnedJobNamespace::Service.servus_job_class).to have_attributes(
          servus_service: OwnedJobNamespace::Service,
          name: nil
        )
      end
    end

    # ActiveJob serializes a job by its class name, and the conflicted service's
    # job has none. Without this guard, perform_later happily enqueues a payload
    # with `job_class: nil` — the failure only surfaces on the worker, far from
    # the call site, which is the same pathology as the bugs this release fixes.
    context 'when call_async is called on the conflicted service' do
      before do
        stub_const('ConflictedCallNamespace', Module.new)
        ConflictedCallNamespace.const_set(:ServiceJob, Class.new(ActiveJob::Base))

        allow(Servus::Support::Logger).to receive(:log_job_class_conflict)

        ConflictedCallNamespace.module_eval('class Service < AsyncFixtureService; end', __FILE__, __LINE__)
      end

      it 'refuses it, naming the constant' do
        expect { ConflictedCallNamespace::Service.call_async(test: 'data') }
          .to raise_error(
            Servus::Extensions::Async::Errors::JobNameConflictError,
            /ConflictedCallNamespace::ServiceJob/
          )
      end

      it 'enqueues no job a worker could not resolve' do
        begin
          ConflictedCallNamespace::Service.call_async(test: 'data')
        rescue Servus::Extensions::Async::Errors::JobNameConflictError
          nil
        end

        expect(ActiveJob::Base.queue_adapter.enqueued_jobs).to be_empty
      end
    end

    # A pending Zeitwerk autoload is the app's constant. Resolving it to find out
    # would run app code in the middle of defining a service.
    context 'when the job constant is a pending autoload' do
      before do
        stub_const('AutoloadNamespace', Module.new)
        AutoloadNamespace.autoload(:ServiceJob, '/nonexistent/service_job.rb')

        allow(Servus::Support::Logger).to receive(:log_job_class_conflict)
      end

      def define_service
        AutoloadNamespace.module_eval('class Service < AsyncFixtureService; end', __FILE__, __LINE__)
      end

      it 'defines the service without raising' do
        expect { define_service }.not_to raise_error
      end

      it 'does not resolve the autoload to decide' do
        define_service

        expect(AutoloadNamespace.autoload?(:ServiceJob)).to eq('/nonexistent/service_job.rb')
      end
    end

    # A generated job left on an unmanaged namespace survives a development reload,
    # so the redefined service has to be able to reclaim its own constant.
    context 'when the constant holds a previously generated job' do
      let(:first) { ReloadNamespace::ServiceJob }

      before do
        stub_const('ReloadNamespace', Module.new)
        ReloadNamespace.module_eval('class Service < AsyncFixtureService; end', __FILE__, __LINE__)
        first

        # A reload replaces the service class; the generated job constant is not
        # Zeitwerk-managed and is still sitting there when the new one is defined.
        ReloadNamespace.send(:remove_const, :Service)
        ReloadNamespace.module_eval('class Service < AsyncFixtureService; end', __FILE__, __LINE__)
      end

      it 'replaces the previously generated job' do
        expect(ReloadNamespace::ServiceJob).not_to equal(first)
      end

      it 'binds the reclaimed constant to the redefined service' do
        expect(ReloadNamespace::ServiceJob.servus_service).to eq(ReloadNamespace::Service)
      end
    end
  end

  describe '.install!' do
    # Servus's railtie force-loads app/events/*_event.rb, and every service named by
    # an `enqueue` there loads with it — before anything touches ActiveJob::Base and
    # therefore before `inherited` exists to publish job constants. A worker resolves
    # jobs by name and never calls call_async, so it failed deserialization.
    context 'with a service defined before the extension installed' do
      before do
        stub_const('PreloadNamespace', Module.new)
        PreloadNamespace.module_eval('class Service < Servus::Base; end', __FILE__, __LINE__)

        # The state a service reaches when it loads before ActiveJob: the class exists,
        # `inherited` never published its job, and nothing has asked for one since.
        PreloadNamespace.send(:remove_const, :ServiceJob)
        PreloadNamespace::Service.remove_instance_variable(:@servus_job_class)
      end

      it 'starts with no job a worker could resolve' do
        expect { 'PreloadNamespace::ServiceJob'.constantize }.to raise_error(NameError)
      end

      it 'backfills the job constant beside the service' do
        Servus::Extensions::Async.install!

        expect(PreloadNamespace.const_defined?(:ServiceJob, false)).to be(true)
      end

      it 'binds the backfilled job to the service' do
        Servus::Extensions::Async.install!

        expect(PreloadNamespace::ServiceJob.servus_service).to eq(PreloadNamespace::Service)
      end
    end

    context 'with services that have no constant to publish under' do
      let!(:anonymous) { Class.new(Servus::Base) }

      # A service whose namespace has gone — the state a stubbed or reloaded
      # constant leaves behind. Resolving its parent would raise.
      # Set and removed directly rather than with stub_const, whose teardown would
      # trip over the constant already being gone.
      let!(:departed) do
        Object.const_set(:DepartedNamespace, Module.new)
        DepartedNamespace.module_eval('class Service < Servus::Base; end', __FILE__, __LINE__)
        DepartedNamespace::Service.tap { Object.send(:remove_const, :DepartedNamespace) }
      end

      it 'installs without raising' do
        expect { Servus::Extensions::Async.install! }.not_to raise_error
      end

      it 'gives an anonymous service no job class' do
        Servus::Extensions::Async.install!

        expect(anonymous.instance_variable_get(:@servus_job_class)).to be_nil
      end

      it 'leaves a departed service as it was' do
        Servus::Extensions::Async.install!

        expect(departed.name).to eq('DepartedNamespace::Service')
      end
    end
  end

  describe 'anonymous services' do
    # ActiveJob resolves a job on the worker by its serialized class name, so
    # there is nothing to serialize for a class with no name.
    it 'raises a named error rather than NoMethodError on nil' do
      expect { Class.new(Servus::Base).call_async(test: 'data') }
        .to raise_error(Servus::Extensions::Async::Errors::AnonymousServiceError, /anonymous/)
    end
  end
end
