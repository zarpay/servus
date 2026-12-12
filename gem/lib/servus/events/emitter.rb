# frozen_string_literal: true

module Servus
  module Events
    # Adds the +emits+ declaration to services: events emitted when a call
    # completes, declines, or raises through +error!+.
    #
    # @example
    #   class CreateUser < Servus::Base
    #     emits :user_created, on: :complete
    #   end
    module Emitter
      extend ActiveSupport::Concern

      # The triggers +emits+ accepts. +:complete+ and +:decline+ are chosen from
      # the result. +:error!+ fires from {Servus::Base#error!} before it raises.
      EMISSION_TRIGGERS = %i[complete decline error!].freeze

      class << self
        # Emits the events declared for the result's outcome. Called after +call+.
        #
        # @param instance [Servus::Base] the service instance
        # @param result [Servus::Response] the service result
        # @return [void]
        def emit_result_events!(instance, result)
          trigger = result.completed? ? :complete : :decline
          instance.send(:emit_events_for, trigger, result)
        end
      end

      class_methods do
        # Declares an event the service emits.
        #
        # @param event_name [Symbol] the event to emit
        # @param on [Symbol] +:complete+, +:decline+ or +:error!+
        # @option options [Symbol] :with instance method that builds the payload
        # @option options [Proc, Symbol] :if emit only when this is truthy
        # @option options [Proc, Symbol] :unless emit only when this is falsy
        # @yield [result] builds the payload, in place of +:with+
        # @yieldparam result [Servus::Response] the service result
        # @yieldreturn [Hash] the event payload
        # @return [void]
        # @raise [ArgumentError] on an unknown trigger
        #
        # @example
        #   emits :user_created, on: :complete do |result|
        #     { user_id: result.data.user.id }
        #   end
        def emits(event_name, on:, **options, &block)
          unless EMISSION_TRIGGERS.include?(on)
            raise ArgumentError,
                  "Invalid trigger: #{on}. Must be one of: #{EMISSION_TRIGGERS.join(', ')}"
          end

          emission = {
            event_name: event_name,
            if_condition: options[:if],
            unless_condition: options[:unless],
            payload_builder: block || options[:with]
          }

          @event_emissions ||= empty_emissions
          @event_emissions[on] << emission
        end

        # @return [Hash{Symbol => Array<Hash>}] the declared emissions, by trigger
        def event_emissions
          @event_emissions || empty_emissions
        end

        # @param trigger [Symbol] +:complete+, +:decline+ or +:error!+
        # @return [Array<Hash>] the emissions declared for it
        def emissions_for(trigger)
          event_emissions[trigger] || []
        end

        private

        # One empty list per trigger, e.g. +{ complete: [], decline: [], error!: [] }+.
        def empty_emissions
          EMISSION_TRIGGERS.to_h { |trigger| [trigger, []] }
        end
      end

      private

      # Builds, validates and dispatches each event declared for the
      # trigger.
      #
      # @param trigger [Symbol] +:complete+, +:decline+ or +:error!+
      # @param result [Servus::Response] the service result
      # @return [void]
      def emit_events_for(trigger, result)
        emissions = self.class.emissions_for(trigger)
        return if emissions.empty?

        Servus::Context.refreshed(self) do
          emissions.each do |emission|
            next unless emission_condition_met?(emission, result)

            payload = build_event_payload(emission, result)
            validate_event_payload!(emission[:event_name], payload)
            Servus::Events::Bus.send(:emit, emission[:event_name], payload, service: self.class)
          end
        end
      end

      def emission_condition_met?(emission, result)
        if_condition     = emission[:if_condition]
        unless_condition = emission[:unless_condition]

        return false if if_condition && !evaluate_emission_condition(if_condition, result)
        return false if unless_condition && evaluate_emission_condition(unless_condition, result)

        true
      end

      # A condition is a Proc or a method name. Both receive the result.
      def evaluate_emission_condition(condition, result)
        if condition.is_a?(Proc)
          instance_exec(result, &condition)
        else
          send(condition, result)
        end
      end

      # Without a builder, the payload is the result's data when it completed,
      # and its reason otherwise.
      def build_event_payload(emission, result)
        builder = emission[:payload_builder]

        if builder.is_a?(Proc)
          instance_exec(result, &builder)
        elsif builder.is_a?(Symbol)
          send(builder, result)
        elsif result.completed?
          result.data
        else
          result.reason
        end
      end

      # An event with no Event class has no schema to check against. That is
      # allowed unless {Servus::Config#require_event_payload_schema} is on.
      #
      # @raise [Servus::ValidationError] if the payload does not match the
      #   Event class's schema
      # @raise [Servus::SchemaRequiredError] if there is no Event class and a
      #   schema is required
      def validate_event_payload!(event_name, payload)
        event_class = Servus::Events::Bus.event_for(event_name)

        if event_class
          Servus::Schema::Validator.validate_event_payload!(event_class, payload)
        elsif Servus.config.require_event_payload_schema
          raise Servus::SchemaRequiredError,
                "#{self.class} emits :#{event_name} but no Event class is registered for it — " \
                'schema missing! require_event_payload_schema is set to true.'
        end
      end
    end
  end
end
