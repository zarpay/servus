# frozen_string_literal: true

module Servus
  # One call of a service: every step between +Service.call+ and the response
  # it returns, in the order they run.
  #
  #   call.servus notification      outermost, in the call's own context; the
  #                                 log lines come from its subscriber
  #     validate the arguments
  #     run #call                   decline or a guard's enforce! ends it early, and
  #                                 rescue_from turns a declared exception
  #                                 into a response
  #     validate the response       so a response that is reported is one that is valid
  #     emit events
  #
  # A response from rescue_from is validated, reported and emitted like any
  # other, so a decline takes the same path wherever it came from.
  #
  # @api private
  class Call
    Validator = Schema::Validator

    # @param service_class [Class] a {Servus::Base} subclass
    # @param args [Hash] the keyword arguments the service was called with
    def initialize(service_class, args)
      @service_class = service_class
      @args          = args
    end

    # @return [Servus::Response]
    # @raise [Servus::ValidationError] when arguments or the response break their schema
    # @raise [StandardError] whatever the service raises and does not rescue
    def run
      Support::Instrumentation.instrument_call(service_class, args) { perform }
    end

    private

    attr_reader :service_class, :args

    def perform
      Validator.validate_arguments!(service_class, args)
      instance = Support::Arguments.build(service_class, args)
      response = respond(instance)
      Validator.validate_result!(service_class, response)
      Events::Emitter.emit_result_events!(instance, response)
      response
    end

    # Runs the service's +call+. A decline ends it with a throw, caught here.
    # An exception the service declared with +rescue_from+ becomes a
    # response; any other is raised.
    def respond(instance)
      catch(:service_declined) { instance.send(:call) }
    rescue StandardError => e
      rescued = Support::Rescuer.response_for(service_class, e)
      raise if rescued.nil?

      rescued
    end
  end
end
