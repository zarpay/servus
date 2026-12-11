# frozen_string_literal: true

require 'json_schemer'
require 'uri'

module Servus
  module Schema
    # Checks data against the schemas a service or event declares.
    #
    # Schemas are read as JSON Schema draft-07 and patterns as ECMAScript, so
    # +^...$+ covers the whole value. A failed check raises a subclass of
    # {Servus::ValidationError}.
    module Validator
      # Formats accepted without a check: a +format+ naming one of these is an
      # annotation. The formats left out (+date-time+, +ipv4+, +ipv6+...) are
      # checked, +uri+ leniently: relative references pass.
      UNCHECKED_FORMATS = %w[
        email
        hostname
        uri-reference
        uri-template
        json-pointer
        date
        time
        idn-email
        idn-hostname
        iri
        iri-reference
        relative-json-pointer
        regex
      ].freeze

      # +contentEncoding+ and +contentMediaType+ are annotations: every
      # encoding and media type is accepted, unchecked.
      # json_schemer looks each one up with +fetch+, and a Hash cannot answer
      # +fetch+ for every key, so this object answers it with a check that
      # always passes.
      ANNOTATION_ONLY = Object.new
      ANNOTATION_ONLY.define_singleton_method(:fetch) do |*|
        proc { |instance| [true, instance] }
      end

      class << self
        # Checks the arguments of a service or guard against its +arguments+
        # schema. A class with no schema takes no arguments, which its
        # +initialize+ enforces.
        #
        # @param service_class [Class] a service or guard class
        # @param args [Hash] the arguments it was called with
        # @return [true]
        # @raise [Servus::InvalidArgumentsError]
        def validate_arguments!(service_class, args)
          schema = service_class.schema_for(:arguments)
          check!(args, schema, Servus::InvalidArgumentsError) { "Invalid arguments for #{service_class.name}" }
          true
        end

        # Checks a completion against the result schema, and a decline as
        # {.validate_reason!} does. A stream's values are checked as they are written.
        #
        # @param service_class [Class]
        # @param response [Servus::Response]
        # @return [Servus::Response] the response, unchanged
        # @raise [Servus::InvalidResultError]
        # @raise [Servus::SchemaRequiredError] when a schema is required and missing
        def validate_result!(service_class, response)
          if response.declined?
            validate_reason!(service_class, response.reason)
          elsif response.data.is_a?(Stream)
            # Nothing to check yet: the writer checks each value as it is written.
          else
            validate_data!(service_class, response.data)
          end

          response
        end

        # Checks a reason's data against its catalog entry's +data+ schema, and
        # its +code+, +kind+ and +data+ against the service's decline schema.
        #
        # @param service_class [Class]
        # @param reason [Servus::Reason]
        # @return [true]
        # @raise [Servus::InvalidResultError]
        def validate_reason!(service_class, reason)
          validate_against_catalog!(service_class, reason)
          validate_against_decline_schema!(service_class, reason)
          true
        end

        # @param service_class [Class]
        # @param value [Object] one value of a stream
        # @return [true]
        # @raise [Servus::InvalidStreamError]
        def validate_stream!(service_class, value)
          check!(value, service_class.schema_for(:stream), InvalidStreamError) do
            "Invalid stream value from #{service_class.name}"
          end
          true
        end

        # @param event_class [Class]
        # @param payload [Hash]
        # @return [true]
        # @raise [Servus::InvalidEventError]
        # @raise [Servus::SchemaRequiredError] when a schema is required and missing
        def validate_event_payload!(event_class, payload)
          schema = required_schema(event_class, :payload, :require_event_payload_schema)
          check!(payload, schema, Servus::InvalidEventError) do
            "Invalid payload for event :#{event_class.event_name}"
          end
          true
        end

        # @param schema [Hash] a compiled schema
        # @param data [Object] JSON-compatible data
        # @return [Array<String>] one message per violation, empty when the data is valid
        def errors(schema, data)
          schemer(schema).validate(data).map { |error| error['error'] }
        end

        private

        def validate_data!(service_class, data)
          schema = required_schema(service_class, :result, :require_service_result_schema)

          check!(data, schema, InvalidResultError) { "Invalid result structure from #{service_class.name}" }
        end

        # The catalog entry may require data, so a decline without any is checked too.
        def validate_against_catalog!(service_class, reason)
          check!(reason.data, reason.entry&.data_schema, InvalidResultError) do
            "Invalid data for decline #{reason.code} from #{service_class.name}"
          end
        end

        # The decline schema describes the reason as a client receives it, so a
        # +code+ +enum+ lists the codes the service may decline with. The
        # message is left out: it is prose, and resolving it can need the very
        # data the schema is checking.
        def validate_against_decline_schema!(service_class, reason)
          described = { code: reason.code, kind: reason.kind, data: reason.data }
          check!(described, service_class.schema_for(:decline), InvalidResultError) do
            "Invalid decline #{reason.code} from #{service_class.name}"
          end
        end

        # The declared schema, or nil when there is none and the config allows that.
        def required_schema(klass, type, config_flag)
          schema = klass.schema_for(type)
          return schema if schema
          return nil unless Servus.config.public_send(config_flag)

          raise Servus::SchemaRequiredError, "#{klass.name} schema missing! #{config_flag} is set to true."
        end

        def check!(data, schema, error_class)
          return unless schema

          violations = errors(schema, data.as_json)
          raise error_class, "#{yield}: #{violations.join(', ')}" unless violations.empty?
        end

        # Compiled validators, kept for as long as their schema is alive.
        def schemer(schema)
          schemers[schema] ||= JSONSchemer.schema(
            stringify(schema),
            meta_schema: JSONSchemer.draft7,
            regexp_resolver: 'ecma',
            formats: formats,
            content_encodings: ANNOTATION_ONLY,
            content_media_types: ANNOTATION_ONLY
          )
        end

        def schemers
          @schemers ||= ObjectSpace::WeakMap.new
        end

        # A format mapped to false is accepted unchecked; +uri+ gets a lenient check.
        def formats
          return @formats if @formats

          formats = {}
          UNCHECKED_FORMATS.each { |format| formats[format] = false }
          formats['uri'] = method(:uri?)

          @formats = formats
        end

        # Relative references are accepted; only a value that does not parse is refused.
        def uri?(value, _format)
          URI.parse(value) if value.is_a?(String)
          true
        rescue URI::InvalidURIError
          false
        end

        # Schemas may be written with symbol keys and symbol values.
        def stringify(value)
          case value
          when Hash   then value.to_h { |key, item| [key.to_s, stringify(item)] }
          when Array  then value.map { |item| stringify(item) }
          when Symbol then value.to_s
          else value
          end
        end
      end
    end
  end
end
