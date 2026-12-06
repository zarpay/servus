# frozen_string_literal: true

module Servus
  # Base class for event definitions: an event's name, its payload schema, and
  # the services to enqueue when it fires.
  #
  # @example
  #   class UserCreated < Servus::Event
  #     schema payload: { type: 'object', required: ['user_id'] }
  #
  #     enqueue SendWelcomeEmail::Service do |payload|
  #       { user_id: payload[:user_id] }
  #     end
  #   end
  class Event
    extend Servus::Schema::Declaration

    # @!method self.schema(payload: nil)
    #   Declares the JSON schema every emitted payload is validated against.
    #
    #   @param payload [Hash] JSON schema for the event payload
    #   @return [void]
    #   @raise [ArgumentError] on an unknown keyword or an explicit nil
    #
    # @!method self.payload_schema
    #   @return [Hash, nil] the compiled payload schema
    declare_schemas :payload

    class << self
      # Sets the event name and registers it with the Bus, or returns the name
      # when called without an argument.
      #
      # @param name [Symbol, nil] the event name to register
      # @return [Symbol, nil] the event name
      # @raise [RuntimeError] if the event already has a name
      def event_name(name = nil)
        return @event_name if name.nil?

        raise "Event already subscribed to :#{@event_name}. Cannot subscribe to :#{name}" if @event_name

        @event_name = name
        Servus::Events::Bus.register_event(name, self)
      end

      # Infers the event name from the class name, unless one is already set.
      # +OrderPlaced+ becomes +:order_placed+. Anonymous classes are skipped.
      #
      # @return [void]
      def ensure_registered!
        return if @event_name
        return if name.nil?

        event_name(name.demodulize.underscore.to_sym)
      end

      # Declares a service to enqueue when the event fires.
      #
      # Invocation is always asynchronous: a reaction that ran inline would put
      # its latency and its failures back into the emitting service.
      #
      # @param service_class [Class] a Servus::Base subclass
      # @param options [Hash] +:queue+, +:wait+, +:wait_until+, +:priority+,
      #   +:job_options+, and the conditions +:if+ and +:unless+
      # @yield [payload] maps the event payload to the service's keyword
      #   arguments; without a block the whole payload is passed
      # @return [void]
      # @raise [ArgumentError] if the removed +async:+ option is passed
      #
      # @example
      #   enqueue SendEmail::Service, queue: :mailers do |payload|
      #     { user_id: payload[:user_id] }
      #   end
      def enqueue(service_class, options = {}, &block)
        reject_async_option!(options)

        @invocations ||= []
        @invocations << {
          service_class: service_class,
          options: options,
          mapper: block || ->(payload) { payload }
        }
      end

      # Explains the rename. Event classes load at boot, where a bare
      # NoMethodError would read like a typo.
      #
      # @raise [NoMethodError] always
      # @deprecated Use {#enqueue}.
      def invoke(*_args, **_options, &)
        raise NoMethodError,
              '`invoke` was renamed to `enqueue` in 1.0.0 — event invocation is always ' \
              'asynchronous. Replace `invoke` with `enqueue`, and drop `async:` if present.'
      end

      # @return [Array<Hash>] the declared invocations
      def invocations
        @invocations || []
      end

      # Emits this event through the Bus. The payload is enriched by
      # {Servus::Config#event_payload_enricher}, then validated.
      #
      # @param payload [Hash] the event payload
      # @return [void]
      # @raise [RuntimeError] if the event has no name
      #
      # @example
      #   UserCreated.emit({ user_id: user.id })
      def emit(payload)
        raise 'No event configured. Call event_name :name first.' unless @event_name

        payload = Servus.config.enrich_event_payload(payload, event_name: @event_name)
        Servus::Schema::Validator.validate_event_payload!(self, payload)

        Servus::Events::Bus.emit(@event_name, payload)
      end

      # @param payload [Hash] the event payload
      # @return [Array<Servus::Events::Invocation>] the invocations whose
      #   conditions the payload meets
      def invocations_for(payload)
        invocations.filter_map do |inv|
          next unless should_invoke?(payload, inv[:options])

          Servus::Events::Invocation.new(
            service: inv[:service_class],
            params: inv[:mapper].call(payload),
            options: inv[:options].except(:if, :unless)
          )
        end
      end

      # Enqueues every invocation the payload calls for.
      #
      # @param payload [Hash] the event payload
      # @return [Array] what each enqueue returned
      def handle(payload)
        invocations_for(payload).map(&:enqueue)
      end

      private

      # Raised when the class is declared, so a stale +async:+ fails on deploy
      # and not on the first emit. +async: false+ is refused too: it asks for
      # synchronous invocation, which no longer exists.
      def reject_async_option!(options)
        return unless options.key?(:async)

        raise ArgumentError,
              '`async:` is no longer a valid option — event invocation is always ' \
              'asynchronous. Remove it from the declaration.'
      end

      def should_invoke?(payload, options)
        return false if options[:if] && !options[:if].call(payload)
        return false if options[:unless]&.call(payload)

        true
      end
    end
  end
end
