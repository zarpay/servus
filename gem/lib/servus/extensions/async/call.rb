# frozen_string_literal: true

module Servus
  module Extensions
    module Async
      # Provides asynchronous service execution via ActiveJob.
      #
      # This module extends {Servus::Base} with the {#call_async} method and, for
      # every service, generates a **named** ActiveJob subclass so background runners
      # (Sidekiq, GoodJob, delayed_job, …) display a meaningful per-service job name
      # instead of one generic class for every invocation.
      #
      # For +Treasury::TransferGold::Service+ the generated job is
      # +Treasury::TransferGold::ServiceJob+ — a sibling constant in the service's
      # parent namespace, subclassing {Servus::Extensions::Async::Job}.
      #
      # @see Call#call_async
      # @see Servus::Extensions::Async::Job
      module Call
        # Enqueues the service for asynchronous execution via ActiveJob.
        #
        # This method schedules the service to run in a background job, supporting
        # all standard ActiveJob options for scheduling, queue routing, and priority.
        #
        # Service arguments are passed as keyword arguments alongside job configuration.
        # Job-specific options are extracted and the remaining arguments are passed
        # to the service's initialize method.
        #
        # The service's own named job class ({#servus_job_class}) is enqueued — the
        # class itself identifies the service, so only the service arguments are
        # serialized as the job payload.
        #
        # @param args [Hash] combined service arguments and job configuration options
        # @option args [ActiveSupport::Duration] :wait delay before execution (e.g., 5.minutes)
        # @option args [Time] :wait_until specific time to execute (e.g., 2.hours.from_now)
        # @option args [Symbol, String] :queue queue name (e.g., :low_priority)
        # @option args [Integer] :priority job priority (adapter-dependent)
        # @option args [Hash] :job_options additional ActiveJob options
        #
        # @return [void]
        # @raise [Servus::Extensions::Async::Errors::JobEnqueueError] if job enqueueing fails
        #
        # @example Basic async execution
        #   Services::SendEmail::Service.call_async(
        #     user_id: 123,
        #     template: :welcome
        #   )
        #
        # @example With delay
        #   Services::SendReminder::Service.call_async(
        #     wait: 1.day,
        #     user_id: 123
        #   )
        #
        # @example With queue and priority
        #   Services::ProcessPayment::Service.call_async(
        #     queue: :critical,
        #     priority: 10,
        #     order_id: 456
        #   )
        #
        # @example With custom job options
        #   Services::GenerateReport::Service.call_async(
        #     wait_until: Date.tomorrow.beginning_of_day,
        #     job_options: { tags: ['reports', 'daily'] },
        #     report_type: :sales
        #   )
        #
        # @note Only available when ActiveJob is loaded (typically in Rails applications)
        # @see Servus::Base.call
        # @see #servus_job_class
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

        # Configures the service's named job class ({#servus_job_class}), exposing the
        # underlying ActiveJob mechanics on a per-service basis.
        #
        # Provides keyword shortcuts for the two most common options (+queue+ and
        # +priority+) and an optional block, evaluated in the job class's context, for
        # the full ActiveJob surface (+retry_on+, +discard_on+, callbacks, etc.).
        #
        # Settings declared here are class-level defaults for the job. Options passed
        # inline to {#call_async} (e.g. +queue:+, +wait:+) are layered on top of them
        # per enqueue via +ActiveJob::Base.set+, so inline options win.
        #
        # @param queue [Symbol, String, nil] the queue to route the job to (+queue_as+)
        # @param priority [Integer, nil] the job priority (adapter-dependent)
        # @yield evaluated in the job class context for full ActiveJob configuration
        # @return [Class<Servus::Extensions::Async::Job>] the configured job class
        #
        # @example Queue and priority
        #   class Payments::Charge::Service < Servus::Base
        #     async queue: :critical, priority: 10
        #   end
        #
        # @example Full ActiveJob configuration via a block
        #   class Payments::Charge::Service < Servus::Base
        #     async do
        #       retry_on Net::OpenTimeout, wait: 5.seconds, attempts: 3
        #       discard_on ActiveJob::DeserializationError
        #     end
        #   end
        #
        # @see #call_async
        # @see #servus_job_class
        def async(queue: nil, priority: nil, &block)
          job = servus_job_class
          job.queue_as(queue)     if queue
          job.priority = priority if priority
          job.class_eval(&block)  if block
          job
        end

        # Returns the named ActiveJob class for this service, generating and memoizing
        # it on first access.
        #
        # For named services the class is normally created eagerly by the {#inherited}
        # hook when the service is defined; this accessor covers anonymous services
        # (e.g. +Class.new(Servus::Base)+ in tests) whose name only becomes available
        # later, and guarantees a class exists whenever one is needed.
        #
        # @return [Class<Servus::Extensions::Async::Job>] the service's job class
        # @see #call_async
        def servus_job_class
          @servus_job_class ||= build_servus_job_class
        end

        # Eagerly generates the named job class when a service subclass is defined.
        #
        # Anonymous subclasses (+Class.new+) have no name yet, so their job is
        # generated lazily by {#servus_job_class} instead.
        #
        # @param subclass [Class<Servus::Base>] the newly defined service
        # @return [void]
        # @api private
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

        # Splits ActiveJob configuration out of the combined argument hash, mutating
        # +args+ so only the service's own arguments remain.
        #
        # @param args [Hash] combined service arguments and job configuration options
        # @return [Hash] the ActiveJob options (+wait+, +queue+, …) for +set+
        # @api private
        def extract_job_options!(args)
          job_options = args.slice(:wait, :wait_until, :queue, :priority)
          job_options.merge!(args.delete(:job_options) || {}) # merge custom job options
          job_options.compact!

          # Remove special keys that shouldn't be passed to the service
          args.except!(:wait, :wait_until, :queue, :priority, :job_options)

          job_options
        end

        # Generates a named job subclass for this service and installs it as a sibling
        # constant in the service's parent namespace.
        #
        # The job subclasses its parent service's job (see {#parent_servus_job_class}),
        # so whatever a base service configures with {#async} — queue, priority,
        # +retry_on+, callbacks — every service beneath it inherits, and a service's
        # own {#async} overrides it as an ActiveJob subclass overrides its parent.
        #
        # The constant is +"#{ServiceConst}Job"+, so +Treasury::TransferGold::Service+
        # yields +Treasury::TransferGold::ServiceJob+. Defining it eagerly (see
        # {#inherited}) means Rails' production eager-load defines every service's job
        # at boot, so worker processes can constantize the serialized job name.
        #
        # An app that already owns that constant keeps it: +Foo+ alongside a
        # hand-written +FooJob+ is ordinary Rails, and overwriting it replaced a real
        # job class with this one silently. The generated class is still returned so
        # the service keeps working, but it is unnamed — {#call_async} refuses it with
        # {Errors::JobNameConflictError} rather than enqueue an unresolvable job.
        #
        # @return [Class<Servus::Extensions::Async::Job>] the generated job class
        # @api private
        def build_servus_job_class
          raise Servus::Events::Errors::AnonymousServiceError.for(self) if name.nil?

          klass = Class.new(parent_servus_job_class)
          klass.servus_service = self

          publish_job_const(servus_job_const_name, klass)

          klass
        end

        # The job class this service's job subclasses: its parent service's, so job
        # configuration follows the service hierarchy. A service directly beneath
        # {Servus::Base}, or beneath an anonymous service with no job of its own,
        # starts from {Servus::Extensions::Async::Job}.
        #
        # @return [Class<Servus::Extensions::Async::Job>] the job class to subclass
        # @api private
        def parent_servus_job_class
          parent = superclass
          return Servus::Extensions::Async::Job unless parent < Servus::Base && parent.name

          parent.servus_job_class
        end

        # @return [String] the sibling constant the service's job is published under
        # @api private
        def servus_job_const_name
          "#{name.demodulize}Job"
        end

        # A job with no name lost its constant to the application (see
        # {#publish_job_const}). ActiveJob serializes a job by its class name, so
        # enqueueing it would succeed and then fail on the worker at
        # deserialization — refuse at the call site instead.
        #
        # @raise [Errors::JobNameConflictError] when the service's job is unnamed
        # @return [void]
        # @api private
        def refuse_nameless_job!
          return unless servus_job_class.name.nil?

          raise Errors::JobNameConflictError.for(self, qualified_const_name(servus_job_const_name))
        end

        # Installs the generated job as a sibling constant, unless the application
        # owns that name — in which case its class is left alone and the skip is
        # logged.
        #
        # @param const_name [String]
        # @param klass [Class<Servus::Extensions::Async::Job>]
        # @return [void]
        # @api private
        def publish_job_const(const_name, klass)
          unless job_const_available?(const_name)
            return Servus::Support::Logger.log_job_class_conflict(self, qualified_const_name(const_name))
          end

          # Reclaiming a stale generated job: drop it first so Ruby does not warn
          # about an already-initialized constant on every reload.
          module_parent.send(:remove_const, const_name) if module_parent.const_defined?(const_name, false)
          module_parent.const_set(const_name, klass)
        end

        # Whether this service may publish its job class as +const_name+.
        #
        # Free names are available, and so is a name already holding a generated job —
        # that is our own constant from a previous definition, which survives a
        # development reload when the parent namespace is +Object+ and therefore
        # unmanaged by Zeitwerk.
        #
        # A pending autoload is treated as the app's without resolving it: forcing the
        # load here would run app code in the middle of defining a service.
        #
        # @param const_name [String]
        # @return [Boolean]
        # @api private
        def job_const_available?(const_name)
          return true unless module_parent.const_defined?(const_name, false)
          return false if module_parent.autoload?(const_name)

          existing = module_parent.const_get(const_name, false)
          existing.is_a?(Class) && existing <= Servus::Extensions::Async::Job
        end

        # @param const_name [String]
        # @return [String] the constant's fully qualified name
        # @api private
        def qualified_const_name(const_name)
          module_parent.equal?(Object) ? const_name : "#{module_parent.name}::#{const_name}"
        end
      end
    end
  end
end
