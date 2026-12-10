# frozen_string_literal: true

require 'logger'

module Servus
  module Support
    # The logger Servus writes through, and the lines it writes outside a
    # call. The lines about calls, streams and events come from
    # {LogSubscriber}.
    class Logger
      # The logger Servus writes through: {Servus::Config#logger}, else
      # +Rails.logger+, else a +$stdout+ logger. Resolved on every read, so
      # Servus follows Rails if the application swaps its logger after boot.
      #
      # @return [::Logger]
      def self.logger
        Servus.config.logger || rails_logger || stdout_logger
      end

      # Expected when code reloads in development. Otherwise it usually means
      # two libraries claim the same fragment key.
      #
      # @param key [String] the schema fragment key that was replaced
      def self.log_schema_override(key)
        logger.warn("Schema fragment #{key.inspect} was already registered with a different value; replacing it.")
      end

      # The application's class is left alone, so +call_async+ on the service
      # cannot be enqueued until one of the two is renamed.
      #
      # @param service_class [Class] the service whose job was not published
      # @param const_name [String] the constant the application already owns
      def self.log_job_class_conflict(service_class, const_name)
        service_class.logger.warn(
          "#{service_class.name} did not publish its generated job as #{const_name} — that constant " \
          'is already defined by the application. The application class is unchanged; ' \
          "#{service_class.name}.call_async cannot be enqueued until the service or the job is renamed."
        )
      end

      # Parameters as logs and notifications show them: records by class and
      # id (see {Rendering}), then filtered by +config.log_filter_parameters+.
      #
      # @param params [Hash]
      # @return [Hash]
      def self.log_parameters(params)
        rendered = Rendering.render(params)
        return rendered if Servus.config.log_filter_parameters.empty?

        Servus.config.parameter_filter.filter(rendered)
      end

      # @return [::Logger, nil] Rails' logger, when Rails is loaded and has one
      def self.rails_logger
        Rails.logger if defined?(Rails) && Rails.respond_to?(:logger)
      end
      private_class_method :rails_logger

      # @return [::Logger] the fallback logger, built once
      def self.stdout_logger
        @stdout_logger ||= ::Logger.new($stdout)
      end
      private_class_method :stdout_logger
    end
  end
end
