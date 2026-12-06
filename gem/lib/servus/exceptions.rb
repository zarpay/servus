# frozen_string_literal: true

module Servus
  # Raised when data breaks a declared schema. It signals a bug, in the caller
  # for arguments and in the service or event for what they produce, so it is
  # not meant to be rescued.
  class ValidationError < StandardError; end

  # A service was called with arguments that break its +arguments+ schema.
  class InvalidArgumentsError < ValidationError; end

  # A service returned a response that breaks its +result+ or +failure+
  # schema, or the +data+ schema of its error's catalog entry.
  class InvalidResultError < ValidationError; end

  # An event was emitted with a payload that breaks its +payload+ schema.
  class InvalidEventError < ValidationError; end

  # A schema is required by configuration and the class declares none.
  class SchemaRequiredError < StandardError; end

  # Raised by {Servus::Base#error!}: a failure the service will not return as
  # a response.
  class Failure < StandardError
    # @return [Servus::Response] the failed response the service would have returned
    attr_reader :response

    # @param response [Servus::Response]
    def initialize(response)
      @response = response
      super(response.error.to_s)
    end

    # @return [Servus::Error]
    def error
      response.error
    end
  end
end
