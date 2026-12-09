# frozen_string_literal: true

module Servus
  module Events
    # Adds the +emits+ declaration to services: events emitted when a call
    # succeeds, fails, or raises through +error!+.
    #
    # @example
    #   class CreateUser < Servus::Base
    #     emits :user_created, on: :success
    #   end
    module Emitter
      extend ActiveSupport::Concern

      # The triggers +emits+ accepts. +:success+ and +:failure+ are chosen from
      # the result. +:error!+ fires from {Servus::Base#error!} before it raises.
      EMISSION_TRIGGERS = %i[success failure error!].freeze

      # Emits the events declared for the result's outcome. Called after +call+.
      #
      # @param instance [Servus::Base] the service instance
      # @param result [Servus::Response] the service result
      # @return [void]
      def self.emit_result_events!(instance, result)
        trigger = result.success? ? :success : :failure
        instance.send(:emit_events_for, trigger, result)
      end

      class_methods do
        # Declares an event the service emits.
        #
        # @param event_name [Symbol] the event to emit
        # @param on [Symbol] +:success+, +:failure+ or +:error!+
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
        #   emits :user_created, on: :success do |result|
        #     { user_id: result.data.user.id }
        #   end
        def emits(event_name, on:, **options, &block)
          unless EMISSION_TRIGGERS.include?(on)
            raise ArgumentError,
                  "Invalid trigger: #{on}. Must be one of: #{EMISSION_TRIGGERS.join(', ')}"
          end

          @event_emissions ||= empty_emissions
          @event_emissions[on] << build_emission(event_name, options, block)
        end

        # @return [Hash{Symbol => Array<Hash>}] the declared emissions, by trigger
        def event_emissions = @event_emissions || empty_emissions

        # @param trigger [Symbol] +:success+, +:failure+ or +:error!+
        # @return [Array<Hash>] the emissions declared for it
        def emissions_for(trigger) = event_emissions[trigger] || []

        private

        # Built from EMISSION_TRIGGERS so the shape cannot drift from the triggers.
        def empty_emissions = EMISSION_TRIGGERS.to_h { |trigger| [trigger, []] }

        def build_emission(event_name, options, block)
          {
            event_name: event_name,
            if_condition: options[:if],
            unless_condition: options[:unless],
            payload_builder: block || options[:with]
          }
        end
      end

      # Builds, enriches, validates and dispatches each event declared for the
      # trigger.
      #
      # @param trigger [Symbol] +:success+, +:failure+ or +:error!+
      # @param result [Servus::Response] the service result
      # @return [void]
      def emit_events_for(trigger, result)
        self.class.emissions_for(trigger).each do |emission|
          next unless emission_condition_met?(emission, result)

          payload = Servus.config.enrich_event_payload(build_event_payload(emission, result),
                                                       event_name: emission[:event_name],
                                                       service: self)
          validate_event_payload!(emission[:event_name], payload)
          Servus::Events::Bus.send(:emit, emission[:event_name], payload)
        end
      end

      def emission_condition_met?(emission, result)
        if_condition = emission[:if_condition]
        unless_condition = emission[:unless_condition]

        return false if if_condition && !evaluate_emission_condition(if_condition, result)
        return false if unless_condition && evaluate_emission_condition(unless_condition, result)

        true
      end

      # A condition is a Proc or a method name. Both receive the result.
      def evaluate_emission_condition(condition, result)
        condition.is_a?(Proc) ? instance_exec(result, &condition) : send(condition, result)
      end

      # @raise [Servus::ValidationError] if the payload does not match the
      #   Event class's schema
      def validate_event_payload!(event_name, payload)
        event_class = Servus::Events::Bus.event_for(event_name)
        return require_event_schema!(event_name) unless event_class

        Servus::Schema::Validator.validate_event_payload!(event_class, payload)
      end

      # An event with no Event class cannot be validated at all, so this is
      # where {Servus::Config#require_event_payload_schema} matters most.
      #
      # @raise [Servus::SchemaRequiredError] if the setting is on
      def require_event_schema!(event_name)
        return unless Servus.config.require_event_payload_schema

        raise Servus::SchemaRequiredError,
              "#{self.class} emits :#{event_name} but no Event class is registered for it — " \
              'schema missing! require_event_payload_schema is set to true.'
      end

      # Without a builder, the payload is the result's data on success and its
      # error otherwise.
      def build_event_payload(emission, result)
        builder = emission[:payload_builder]

        if builder.is_a?(Proc)
          instance_exec(result, &builder)
        elsif builder.is_a?(Symbol)
          # Method-based payload builder
          send(builder, result)
        elsif result.success?
          # Default for success: return data
          result.data
        else
          # Default for failure/error: return error
          result.error
        end
      end
    end
  end
end
