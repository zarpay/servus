# frozen_string_literal: true

module Servus
  # One call of a service: every step between +Service.call+ and the response
  # it returns, in the order they run.
  #
  #   call.servus notification      outermost, so it reports what the caller gets
  #     log exceptions              those that escape the call
  #       log the call
  #       validate the arguments
  #       run #call                 a guard or failure ends it early, and
  #                                 rescue_from turns a declared exception
  #                                 into a response
  #       validate the response     so a response that is logged is one that is valid
  #       log the outcome
  #       emit events
  #
  # A response from rescue_from is validated, logged and emitted like any
  # other, so a failure takes the same path wherever it came from.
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

    # @return [Servus::Response]
    # @raise [Servus::ValidationError] when arguments or the response break their schema
    # @raise [StandardError] whatever the service raises and does not rescue
    def run
      Support::Instrumentation.instrument_call(service_class, args) do
        logging_exceptions { perform }
      end
    end

    private

    attr_reader :service_class, :args

    def logging_exceptions
      yield
    rescue Servus::ValidationError => e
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

      Events::Emitter.emit_result_events!(instance, response)
      response
    end

    # Runs the service's own +call+. Guards and +failure+ throw their
    # response to here, and +rescue_from+ answers the exceptions it declares.
    def execute(instance)
      started = now
      response = respond(instance)
      Validator.validate_result!(service_class, response)
      log_outcome(response, now - started)
      response
    end

    def respond(instance)
      catch(:service_failure) { instance.send(:call) }
    rescue StandardError => e
      Support::Rescuer.response_for(service_class, e) || raise
    end

    def log_outcome(response, duration)
      if response.failure? && response.error.guard?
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
