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

    # The options +enqueue+ accepts.
    ENQUEUE_OPTIONS = %i[queue wait wait_until priority if unless].freeze

    # @!method self.schema(payload: nil)
    #   Declares the JSON schema every emitted payload is validated against.
    #
    #   @param payload [Hash] JSON schema for the event payload
    #   @return [void]
    #   @raise [ArgumentError] on an unknown keyword or an explicit nil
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
      #   and the conditions +:if+ and +:unless+
      # @yield [payload] maps the event payload to the service's keyword
      #   arguments; without a block the whole payload is passed
      # @return [void]
      # @raise [ArgumentError] for an option it does not know
      #
      # @example
      #   enqueue SendEmail::Service, queue: :mailers do |payload|
      #     { user_id: payload[:user_id] }
      #   end
      def enqueue(service_class, options = {}, &block)
        verify_enqueue_options!(options)

        @invocations ||= []
        @invocations << {
          service_class: service_class,
          options: options,
          mapper: block || ->(payload) { payload }
        }
      end

      # @return [Array<Hash>] the declared invocations
      def invocations
        @invocations || []
      end

      # Emits this event: validates the payload against its schema, then
      # hands it to the Bus.
      #
      # @param payload [Hash]
      # @return [void]
      # @raise [Servus::ValidationError] for a payload that breaks the schema
      #
      # @example
      #   UserCreated.emit({ user_id: user.id })
      def emit(payload)
        raise 'No event configured. Call event_name :name first.' unless @event_name

        Servus::Schema::Validator.validate_event_payload!(self, payload)
        Servus::Events::Bus.send(:emit, @event_name, payload)
      end

      # @param payload [Hash] the event payload
      # @return [Array<Servus::Events::Invocation>] the invocations whose
      #   conditions the payload meets
      def invocations_for(payload)
        matching = invocations.select do |invocation|
          should_invoke?(payload, invocation[:options])
        end

        matching.map do |invocation|
          scheduling_options = invocation[:options].except(:if, :unless)
          service            = invocation[:service_class]
          arguments          = invocation[:mapper].call(payload)

          raise Servus::Events::Errors::InvalidArgumentsError.for(self, service, arguments) unless arguments.is_a?(Hash)

          Servus::Events::Invocation.new(
            service: service,
            params: arguments,
            options: scheduling_options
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

      # Raised when the class is declared, so a mistyped option fails on
      # deploy and not on the first emit.
      def verify_enqueue_options!(options)
        unknown = options.keys - ENQUEUE_OPTIONS
        return if unknown.empty?

        word    = 'option'.pluralize(unknown.size)
        given   = unknown.map(&:inspect).join(', ')
        known   = ENQUEUE_OPTIONS.map(&:inspect).join(', ')
        message = "unknown enqueue #{word} #{given}. Known: #{known}."

        raise ArgumentError, message
      end

      # Checks the +:if+ and +:unless+ conditions given to +enqueue+.
      def should_invoke?(payload, options)
        if_condition     = options[:if]
        unless_condition = options[:unless]

        return false if if_condition && !if_condition.call(payload)
        return false if unless_condition&.call(payload)

        true
      end
    end
  end
end
