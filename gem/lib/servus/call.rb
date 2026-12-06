# frozen_string_literal: true

module Servus
  # One call of a service: every step between +Service.call+ and the response
  # it returns, in the order they run.
  #
  #   call.servus notification      outermost, so it reports what the caller gets
  #     rescue_from                 declared exceptions become responses
  #       log exceptions            before rescue_from sees them
  #         log the call
  #         validate the arguments
  #         run #call               a guard or failure! ends it early
  #         log the outcome
  #         validate the response
  #         emit events
  #
  # @api private
  class Call
    Logger = Support::Logger
    Validator = Schema::Validator

    # @param service_class [Class] a {Servus::Base} subclass
    # @param args [Hash] the keyword arguments the service was called with
    def initialize(service_class, args)
      @service_class = service_class
      @args = args
    end

    # @return [Servus::Support::Response]
    # @raise [Servus::Support::Errors::ValidationError] when arguments or the response break their schema
    # @raise [StandardError] whatever the service raises and does not rescue
    def run
      Support::Instrumentation.instrument_call(service_class, args) do
        rescuing { logging_exceptions { perform } }
      end
    end

    private

    attr_reader :service_class, :args

    def rescuing
      yield
    rescue StandardError => e
      Support::Rescuer.response_for(service_class, e) || raise
    end

    def logging_exceptions
      yield
    rescue Support::Errors::ValidationError => e
      Logger.log_validation_error(service_class, e)
      raise
    rescue StandardError => e
      Logger.log_exception(service_class, e)
      raise
    end

    def perform
      Logger.log_call(service_class, args)
      Validator.validate_arguments!(service_class, args)

      instance = service_class.send(:new, **args)
      response = execute(instance)

      Validator.validate_result!(service_class, response)
      Events::Emitter.emit_result_events!(instance, response)
      response
    end

    # Runs the service's own +call+. Guards and +failure!+ throw their
    # response to here.
    def execute(instance)
      started = now
      response = catch(:service_failure) { instance.send(:call) }
      log_outcome(response, now - started)
      response
    end

    def log_outcome(response, duration)
      if response.failure? && response.error.is_a?(Support::Errors::GuardError)
        Logger.log_guard_failure(service_class, response.error)
      else
        Logger.log_result(service_class, response, duration)
      end
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
