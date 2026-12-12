# frozen_string_literal: true

module Servus
  # Raised when data breaks a declared schema. It signals a bug, in the caller
  # for arguments and in the service or event for what they produce, so it is
  # not meant to be rescued.
  class ValidationError < StandardError; end

  # A service was called with arguments that break its +arguments+ schema.
  class InvalidArgumentsError < ValidationError; end

  # A service returned a response that breaks its +result+ or +decline+
  # schema, or the +data+ schema of its reason's catalog entry.
  class InvalidResultError < ValidationError; end

  # A stream wrote a value that breaks its service's +stream+ schema.
  class InvalidStreamError < ValidationError; end

  # An event was emitted with a payload that breaks its +payload+ schema.
  class InvalidEventError < ValidationError; end

  # A schema is required by configuration and the class declares none.
  class SchemaRequiredError < StandardError; end

  # A service or guard defines its own +initialize+. Servus builds them from
  # their +arguments+ schema, so the schema is the only place arguments are
  # declared.
  class InitializerDefinedError < StandardError; end
end
