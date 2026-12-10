# frozen_string_literal: true

module Servus
  module Extensions
    module Async
      # Adds +call_async+ to {Servus::Base}, and gives every service a named
      # ActiveJob subclass so job runners show one job name per service.
      # +Treasury::TransferGold::Service+ gets +Treasury::TransferGold::ServiceJob+.
      module Call
        # Enqueues the service through ActiveJob. Every keyword is an argument
        # of the service; scheduling for this one call goes through {#set}, and
        # the service's defaults through {#async}.
        #
        # @param args [Hash] the service's arguments
        # @return [ActiveJob::Base, false] the enqueued job
        # @raise [Servus::Extensions::Async::Errors::JobEnqueueError] if enqueueing fails
        #
        # @example
        #   Reports::Generate::Service.call_async(report_type: :sales)
        def call_async(**args)
          enqueue_async(args, {})
        end

        # Scheduling for one call: returns an object whose +call_async+
        # enqueues this service with these options. They win over the
        # service's {#async} defaults.
        #
        # @param options [Hash] ActiveJob scheduling options
        # @option options [ActiveSupport::Duration] :wait delay before the job runs
        # @option options [Time] :wait_until time to run the job at
        # @option options [Symbol, String] :queue queue name
        # @option options [Integer] :priority job priority (adapter-dependent)
        # @return [Servus::Extensions::Async::ConfiguredCall]
        # @raise [ArgumentError] for an option ActiveJob does not schedule by
        #
        # @example
        #   Reports::Generate::Service.set(queue: :low, wait: 1.hour).call_async(report_type: :sales)
        def set(**options)
          ConfiguredCall.new(self, options)
        end

        # Configures the service's job class: its defaults for every
        # +call_async+. The block is evaluated in the job class, so it takes
        # ActiveJob's own class methods.
        #
        # @yield evaluated in the job class
        # @return [Class<Servus::Extensions::Async::Job>] the job class
        # @raise [ArgumentError] without a block, or given options (the 1.x form)
        #
        # @example
        #   async do
        #     queue_as :critical
        #     queue_with_priority 5
        #     retry_on Net::OpenTimeout, attempts: 3
        #   end
        def async(*args, **options, &block)
          unless args.empty? && options.empty? && block
            raise ArgumentError,
                  "async takes only a block, evaluated in #{self}'s job class: " \
                  'async do queue_as :critical end'
          end

          job_class = servus_job_class
          job_class.class_eval(&block)
          job_class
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

        # Enqueues the job with the scheduling options of one call.
        def enqueue_async(args, options)
          refuse_nameless_job!

          # The named job class identifies the service, so only args are serialized.
          job = servus_job_class
          job = job.set(**options) unless options.empty?

          enqueue_servus_job(job, args)
        rescue Servus::Failure,
               Servus::ValidationError,
               Servus::SchemaRequiredError,
               Servus::Events::Errors::Error,
               Errors::AsyncError
          # With the :inline and :test adapters perform_later runs the service,
          # so Servus's own errors surface here — as do this extension's own,
          # like the name-conflict refusal above. Wrapping any of them as an
          # enqueue failure would blame the wrong layer.
          raise
        rescue StandardError => e
          raise Errors::JobEnqueueError, "Failed to enqueue async job for #{self}: #{e.message}"
        end

        # A job with no name lost its constant to the application. It would
        # enqueue and then fail on the worker, so refuse at the call site.
        #
        # @raise [Errors::JobNameConflictError]
        def refuse_nameless_job!
          return unless servus_job_class.name.nil?

          raise Errors::JobNameConflictError.for(self, qualified_const_name(servus_job_const_name))
        end

        # Wraps the enqueue in an +enqueue.servus+ notification, but only when
        # someone listens: building the logged arguments is not free.
        def enqueue_servus_job(job, args)
          someone_listening = ActiveSupport::Notifications.notifier.listening?('enqueue.servus')
          return job.perform_later(**args) unless someone_listening

          payload = {
            service: self,
            args: Servus::Support::Logger.log_parameters(args)
          }
          ActiveSupport::Notifications.instrument('enqueue.servus', payload) do
            payload[:job] = job.perform_later(**args)
          end
        end

        # Generates the job class and publishes it beside the service as
        # +"#{ServiceConst}Job"+. It subclasses the parent service's job, so
        # {#async} configuration is inherited along the service hierarchy.
        def build_servus_job_class
          raise Servus::Events::Errors::AnonymousServiceError.for(self) if name.nil?

          klass                = Class.new(parent_servus_job_class)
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

        # The constant's full name, e.g. +"Treasury::TransferGold::ServiceJob"+.
        def qualified_const_name(const_name)
          if module_parent.equal?(Object)
            const_name
          else
            "#{module_parent.name}::#{const_name}"
          end
        end
      end
    end
  end
end
