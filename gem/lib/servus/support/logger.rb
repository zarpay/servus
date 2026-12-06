# frozen_string_literal: true

require 'logger'

module Servus
  module Support
    # Writes Servus's log lines. Lines about a service go through that service's
    # {Servus::Base.logger}; the rest go through {.logger}.
    class Logger
      # The logger Servus writes through: {Servus::Config#logger}, else
      # +Rails.logger+, else a +$stdout+ logger. Resolved on every read, so
      # Servus follows Rails if the application swaps its logger after boot.
      #
      # @return [::Logger]
      def self.logger
        Servus.config.logger || rails_logger || stdout_logger
      end

      # @param service_class [Class]
      # @param args [Hash] the service's arguments, filtered by +config.log_filter_parameters+
      def self.log_call(service_class, args)
        rendered = log_parameters(args)
        service_class.logger.info("Calling #{service_class.name} with args: #{rendered.inspect}")
      end

      # @param service_class [Class]
      # @param result [Servus::Response]
      # @param duration [Float] seconds
      def self.log_result(service_class, result, duration)
        if result.success?
          log_success(service_class, duration)
        else
          log_failure(service_class, result.error, duration)
        end
      end

      # @param service_class [Class]
      # @param duration [Float] seconds
      def self.log_success(service_class, duration)
        service_class.logger.info("#{service_class.name} succeeded in #{duration.round(3)}s")
      end

      # @param service_class [Class]
      # @param error [Servus::Error]
      # @param duration [Float] seconds
      def self.log_failure(service_class, error, duration)
        service_class.logger.warn("#{service_class.name} failed in #{duration.round(3)}s with error: #{error}")
      end

      # @param service_class [Class]
      # @param error [Servus::Error] the guard's error
      def self.log_guard_failure(service_class, error)
        service_class.logger.warn("#{service_class.name} guard failed: #{error.message}")
      end

      # @param event_name [Symbol]
      # @param payload [Hash]
      # @param event_id [String] the event's correlation ID
      # @param duration_ms [Float] how long dispatch took
      def self.log_event(event_name, payload, event_id:, duration_ms:)
        logger.info("[#{event_id}] Event :#{event_name} (#{duration_ms.round(1)}ms) #{payload.inspect}")
      end

      # @param service_class [Class]
      # @param error [Servus::ValidationError]
      def self.log_validation_error(service_class, error)
        service_class.logger.error("#{service_class.name} validation error: #{error.message}")
      end

      # Logs the end of a stream: how much it wrote, and what it failed with.
      #
      # @param service_class [Class]
      # @param written [Integer] how many values were written
      # @param error [Servus::Error, nil] the error the stream failed with
      def self.log_stream(service_class, written, error)
        if error
          service_class.logger.warn("#{service_class.name} stream failed after #{written} values with error: #{error}")
        else
          service_class.logger.info("#{service_class.name} streamed #{written} values")
        end
      end

      # @param service_class [Class]
      # @param exception [Exception] the exception the service did not rescue
      def self.log_exception(service_class, exception)
        service_class.logger.error(
          "#{service_class.name} uncaught exception: #{exception.class} - #{exception.message}"
        )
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

      # @param params [Hash]
      # @return [Hash] the parameters, filtered by +config.log_filter_parameters+
      def self.log_parameters(params)
        if Servus.config.log_filter_parameters.empty?
          params
        else
          Servus.config.parameter_filter.filter(params)
        end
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
