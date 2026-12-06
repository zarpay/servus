# frozen_string_literal: true

module Servus
  module Extensions
    module Async
      # Adds +call_async+ to {Servus::Base}, and gives every service a named
      # ActiveJob subclass so job runners show one job name per service.
      # +Treasury::TransferGold::Service+ gets +Treasury::TransferGold::ServiceJob+.
      module Call
        # Enqueues the service through ActiveJob. Job options are taken out of
        # +args+; the rest are the service's arguments.
        #
        # @param args [Hash] service arguments and job options
        # @option args [ActiveSupport::Duration] :wait delay before the job runs
        # @option args [Time] :wait_until time to run the job at
        # @option args [Symbol, String] :queue queue name
        # @option args [Integer] :priority job priority (adapter-dependent)
        # @option args [Hash] :job_options any other ActiveJob options
        # @return [void]
        # @raise [Servus::Extensions::Async::Errors::JobEnqueueError] if enqueueing fails
        #
        # @example
        #   Reports::Generate::Service.call_async(queue: :low, wait: 1.hour, report_type: :sales)
        def call_async(**args)
          refuse_nameless_job!

          job_options = extract_job_options!(args)

          # The named job class identifies the service — only args are serialized.
          job = job_options.any? ? servus_job_class.set(**job_options) : servus_job_class
          enqueue_servus_job(job, args)
        rescue Servus::Failure, Servus::ValidationError, Servus::SchemaRequiredError, Servus::Events::Errors::Error,
               Errors::AsyncError
          # With the :inline and :test adapters perform_later runs the service,
          # so Servus's own errors surface here — as do this extension's own,
          # like the name-conflict refusal above. Wrapping any of them as an
          # enqueue failure would blame the wrong layer.
          raise
        rescue StandardError => e
          raise Errors::JobEnqueueError, "Failed to enqueue async job for #{self}: #{e.message}"
        end

        # Configures the service's job class. Options passed to {#call_async}
        # override what is set here.
        #
        # @param queue [Symbol, String, nil] the queue to route the job to
        # @param priority [Integer, nil] the job priority (adapter-dependent)
        # @yield evaluated in the job class, for +retry_on+, +discard_on+, callbacks
        # @return [Class<Servus::Extensions::Async::Job>] the job class
        #
        # @example
        #   async queue: :critical do
        #     retry_on Net::OpenTimeout, attempts: 3
        #   end
        def async(queue: nil, priority: nil, &block)
          job = servus_job_class
          job.queue_as(queue)     if queue
          job.priority = priority if priority
          job.class_eval(&block)  if block
          job
        end

        # @return [Class<Servus::Extensions::Async::Job>] the service's job class,
        #   generated on first use
        def servus_job_class
          @servus_job_class ||= build_servus_job_class
        end

        # Generates the job class as soon as a named service is defined, so a
        # production eager load defines every job before a worker looks one up.
        def inherited(subclass)
          super
          subclass.servus_job_class if subclass.name
        end

        private

        def enqueue_servus_job(job, args)
          return job.perform_later(**args) unless ActiveSupport::Notifications.notifier.listening?('enqueue.servus')

          payload = { service: self, args: Servus::Support::Logger.log_parameters(args) }
          ActiveSupport::Notifications.instrument('enqueue.servus', payload) do
            payload[:job] = job.perform_later(**args)
          end
        end

        # Removes the job options from +args+ and returns them.
        def extract_job_options!(args)
          job_options = args.slice(:wait, :wait_until, :queue, :priority)
          job_options.merge!(args.delete(:job_options) || {}) # merge custom job options
          job_options.compact!

          # Remove special keys that shouldn't be passed to the service
          args.except!(:wait, :wait_until, :queue, :priority, :job_options)

          job_options
        end

        # Generates the job class and publishes it beside the service as
        # +"#{ServiceConst}Job"+. It subclasses the parent service's job, so
        # {#async} configuration is inherited along the service hierarchy.
        def build_servus_job_class
          raise Servus::Events::Errors::AnonymousServiceError.for(self) if name.nil?

          klass = Class.new(parent_servus_job_class)
          klass.servus_service = self

          publish_job_const(servus_job_const_name, klass)

          klass
        end

        # The parent service's job class, or {Servus::Extensions::Async::Job} for
        # a service directly beneath {Servus::Base} or an anonymous service.
        def parent_servus_job_class
          parent = superclass
          return Servus::Extensions::Async::Job unless parent < Servus::Base && parent.name

          parent.servus_job_class
        end

        def servus_job_const_name
          "#{name.demodulize}Job"
        end

        # A job with no name lost its constant to the application. It would
        # enqueue and then fail on the worker, so refuse at the call site.
        #
        # @raise [Errors::JobNameConflictError]
        def refuse_nameless_job!
          return unless servus_job_class.name.nil?

          raise Errors::JobNameConflictError.for(self, qualified_const_name(servus_job_const_name))
        end

        # Publishes the job constant, unless the application owns that name. Its
        # class is then left alone and the skip is logged.
        def publish_job_const(const_name, klass)
          unless job_const_available?(const_name)
            return Servus::Support::Logger.log_job_class_conflict(self, qualified_const_name(const_name))
          end

          # Reclaiming a stale generated job: drop it first so Ruby does not warn
          # about an already-initialized constant on every reload.
          module_parent.send(:remove_const, const_name) if module_parent.const_defined?(const_name, false)
          module_parent.const_set(const_name, klass)
        end

        # A name is available when it is free or already holds a generated job
        # from a previous definition. A pending autoload is the application's:
        # resolving it here would run app code while a service is being defined.
        def job_const_available?(const_name)
          return true unless module_parent.const_defined?(const_name, false)
          return false if module_parent.autoload?(const_name)

          existing = module_parent.const_get(const_name, false)
          existing.is_a?(Class) && existing <= Servus::Extensions::Async::Job
        end

        def qualified_const_name(const_name)
          module_parent.equal?(Object) ? const_name : "#{module_parent.name}::#{const_name}"
        end
      end
    end
  end
end
