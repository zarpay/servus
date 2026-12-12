# frozen_string_literal: true

require_relative '../namespacing'

module Servus
  module Generators
    # Generates an event and its spec.
    #
    # @example
    #   rails g servus:event treasury/gold_transferred
    #
    #   app/events/treasury/gold_transferred_event.rb
    #   spec/events/treasury/gold_transferred_event_spec.rb
    class EventGenerator < Rails::Generators::NamedBase
      include Namespacing

      source_root File.expand_path('templates', __dir__)

      class_option :no_docs,
                   type: :boolean,
                   default: false,
                   desc: 'Skip documentation comments in generated files'

      # Writes the event class and its spec.
      #
      # @return [void]
      def create_event_file
        template 'event.rb.erb', event_path
        template 'event_spec.rb.erb', event_spec_path
      end

      private

      # The name without the suffix, so +gold_transferred_event+ and
      # +gold_transferred+ generate the same class.
      def file_name
        super.delete_suffix('_event')
      end

      def event_path
        File.join(Servus.config.events_dir, "#{file_path}_event.rb")
      end

      def event_spec_path
        File.join(Servus.config.tests_dir, spec_dir, "#{file_path}_event_spec.rb")
      end

      def spec_dir
        Servus.config.events_dir.delete_prefix('app/')
      end

      def event_class_name
        "#{class_name}Event"
      end

      # The modules the class is written inside, one per folder of the name.
      def modules
        class_path.map(&:camelize)
      end
    end
  end
end
