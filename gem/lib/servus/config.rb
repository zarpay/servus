# frozen_string_literal: true

# Servus namespace
module Servus
  # Global settings for Servus. Read them through {Servus.config} and change
  # them in a {Servus.configure} block.
  #
  # @example
  #   Servus.configure do |config|
  #     config.require_service_arguments_schema = true
  #   end
  class Config
    # Where event classes live. Defaults to +"app/events"+.
    #
    # @return [String]
    attr_accessor :events_dir

    # Where services live. Defaults to +"app/services"+.
    #
    # @return [String]
    attr_accessor :services_dir

    # Where guard classes live. Defaults to +"app/guards"+.
    #
    # @return [String]
    attr_accessor :guards_dir

    # Where generators write specs. Defaults to +"spec"+.
    #
    # @return [String]
    attr_accessor :tests_dir

    # Whether the built-in guards are loaded. Defaults to +true+.
    #
    # @return [Boolean]
    attr_accessor :include_default_guards

    # Whether a service without an arguments schema raises
    # {Servus::SchemaRequiredError} when called. Defaults to +false+.
    #
    # @return [Boolean]
    attr_accessor :require_service_arguments_schema

    # Whether a service without a result schema raises
    # {Servus::SchemaRequiredError} when it succeeds. Defaults to +false+.
    #
    # @return [Boolean]
    attr_accessor :require_service_result_schema

    # Whether an event without a payload schema raises
    # {Servus::SchemaRequiredError} when emitted. Defaults to +false+.
    #
    # @return [Boolean]
    attr_accessor :require_event_payload_schema

    # The logger Servus writes through. Left +nil+ (the default), {Servus.logger}
    # resolves to +Rails.logger+, or a +$stdout+ logger outside Rails.
    #
    # @return [::Logger, nil]
    attr_accessor :logger

    # A callable that adds to every event payload before it is validated,
    # such as who caused the event. Defaults to +nil+: payloads are emitted
    # as built.
    #
    # @return [#call, nil]
    #
    # @example
    #   config.event_payload_enricher = lambda do |payload, event_name:, service:|
    #     payload.merge(meta: { actor: Current.user&.id })
    #   end
    attr_accessor :event_payload_enricher

    # The payload an event is emitted with: as built, or as the
    # {#event_payload_enricher} returns it.
    #
    # @param payload [Hash] the payload as built
    # @param event_name [Symbol] the event being emitted
    # @param service [Servus::Base, nil] the service emitting it, if one is
    # @return [Hash]
    def enrich_event_payload(payload, event_name:, service: nil)
      return payload unless event_payload_enricher

      event_payload_enricher.call(payload, event_name:, service:)
    end

    # Where the error catalog is read from, when no path is configured.
    DEFAULT_ERRORS_PATH = 'config/servus/errors.yml'

    # The directory relative paths are taken from: the application root in
    # Rails, and otherwise the working directory unless one is set.
    #
    # @return [String]
    def root
      (@root || Dir.pwd).to_s
    end

    # @param value [String, Pathname]
    attr_writer :root

    # The YAML file, or glob of files, the error catalog is read from,
    # relative to {#root}. Defaults to {DEFAULT_ERRORS_PATH}.
    #
    # @return [String]
    attr_accessor :errors_path

    # Whether every failure must name a catalogued code. +:open+ (the default)
    # also accepts a failure that names only a kind; +:strict+ raises
    # {Servus::Errors::UncataloguedError} for those.
    #
    # @return [Symbol]
    attr_accessor :error_catalog

    # Which values of a stream are checked against the service's +stream+
    # schema: only the +:first+ (the default), +:all+ of them, or none (+:off+). A service
    # can set its own with +stream_validation+.
    #
    # @return [Symbol]
    attr_accessor :stream_validation

    # The routers that resolve which services an event enqueues, in order.
    # Defaults to one {Servus::Events::ClassRouter}.
    #
    # @return [Array<Servus::Events::Router>]
    attr_writer :routers

    # @return [Array<Servus::Events::Router>]
    def routers
      @routers || [Servus::Events::ClassRouter.new]
    end

    # Whether services can only be run through {Servus::Base.call}: +.new+
    # and the instance +#call+ are private. Defaults to +true+.
    #
    # @return [Boolean]
    attr_reader :lockdown_enabled

    # Keys whose values are logged as +[FILTERED]+ in service arguments, in
    # any notation ActiveSupport::ParameterFilter accepts. Defaults to +[]+.
    #
    # @return [Array]
    attr_reader :log_filter_parameters

    # The list is frozen on assignment: assign a new list to change it.
    #
    # @param value [Array] parameter filter patterns
    def log_filter_parameters=(value)
      @log_filter_parameters = Array(value).dup.freeze
      @parameter_filter      = nil
    end

    # @return [ActiveSupport::ParameterFilter] built from {#log_filter_parameters}
    def parameter_filter
      @parameter_filter ||= ActiveSupport::ParameterFilter.new(log_filter_parameters)
    end

    # Takes effect at once, on {Servus::Base} and its subclasses.
    #
    # @param value [Boolean]
    def lockdown_enabled=(value)
      @lockdown_enabled = value
      Servus::Base.apply_lockdown!
    end

    def initialize
      set_default_directories
      @include_default_guards           = true
      @lockdown_enabled                 = true
      @require_service_arguments_schema = false
      @require_service_result_schema    = false
      @require_event_payload_schema     = false
      @log_filter_parameters            = [].freeze
      @errors_path                      = DEFAULT_ERRORS_PATH
      @error_catalog                    = :open
      @stream_validation                = :first
    end

    def set_default_directories
      @guards_dir   = 'app/guards'
      @events_dir   = 'app/events'
      @services_dir = 'app/services'
      @tests_dir    = 'spec'
    end
  end

  # @return [Servus::Config] the global configuration
  def self.config
    @config ||= Config.new
  end

  # The logger Servus writes through: {Config#logger}, +Rails.logger+, or a
  # +$stdout+ logger.
  #
  # @return [::Logger]
  def self.logger
    Servus::Support::Logger.logger
  end

  # @yieldparam config [Servus::Config]
  #
  # @example
  #   Servus.configure do |config|
  #     config.require_service_result_schema = true
  #   end
  def self.configure
    yield(config)
  end
end
