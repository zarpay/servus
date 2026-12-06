# frozen_string_literal: true

# Servus namespace
module Servus
  # Configuration settings for the Servus gem.
  #
  # Manages global configuration options for services, events, guards, and
  # logging. Access the configuration via {Servus.config} or
  # modify via {Servus.configure}.
  #
  # @example Configuring Servus
  #   Servus.configure do |config|
  #     config.require_service_arguments_schema = true
  #   end
  #
  # @see Servus.config
  # @see Servus.configure
  class Config
    # The directory where Event classes are located.
    #
    # Defaults to `Rails.root/app/events` in Rails applications.
    #
    # @return [String] the events directory path
    attr_accessor :events_dir

    # The directory where services are located.
    #
    # Defaults to `Rails.root/app/services` in Rails applications.
    #
    # @return [String] the services directory path
    attr_accessor :services_dir

    # The directory where guard classes are located.
    #
    # Defaults to `Rails.root/app/guards` in Rails applications.
    #
    # @return [String] the guards directory path
    attr_accessor :guards_dir

    # The directory where generated spec/test files are placed.
    #
    # Defaults to `"spec"`. Projects using Minitest or a custom test layout
    # can override this (e.g., `"test"`) so generators write files into the
    # correct location.
    #
    # @return [String] the tests directory path
    attr_accessor :tests_dir

    # Whether to include the default built-in guards (EnsurePresent, EnsurePositive).
    #
    # @return [Boolean] true to include default guards, false to exclude them
    attr_accessor :include_default_guards

    # Whether to require all services to define an arguments schema.
    #
    # When enabled, raises {Servus::SchemaRequiredError} when
    # a service is called without an arguments schema defined.
    #
    # @return [Boolean] true to require arguments schemas, false to allow schema-less services
    attr_accessor :require_service_arguments_schema

    # Whether to require all services to define a result schema.
    #
    # When enabled, raises {Servus::SchemaRequiredError} when
    # a service returns a successful response without a result schema defined.
    # Failure schemas remain optional regardless of this setting.
    #
    # @return [Boolean] true to require result schemas, false to allow schema-less services
    attr_accessor :require_service_result_schema

    # Whether to require all event classes to define a payload schema.
    #
    # When enabled, raises {Servus::SchemaRequiredError} when
    # an event validates a payload without a payload schema defined.
    #
    # @return [Boolean] true to require payload schemas, false to allow schema-less events
    attr_accessor :require_event_payload_schema

    # The logger Servus writes through.
    #
    # Left +nil+ (the default), Servus resolves one itself: `Rails.logger`
    # when Rails is loaded, otherwise a `$stdout` logger. Read the resolved
    # logger through {Servus.logger}.
    #
    # @return [::Logger, nil] the configured logger, or nil when none is set
    #
    # @example
    #   Servus.configure do |config|
    #     config.logger = SemanticLogger[Servus]
    #   end
    attr_accessor :logger

    # What to add to every event payload, beside what each event is about.
    #
    # A callable given the payload as built, the event's name and the service
    # emitting it (+nil+ for {Servus::Event.emit}), returning the payload to
    # validate and dispatch. Applied on both emission paths, before the payload
    # is validated, so an Event's schema can require what it adds. Use it for
    # what every event should say the same way, such as who caused it, rather
    # than having each service build it into its own payloads.
    #
    # @return [#call, nil] the enricher, or nil to emit payloads as built
    #
    # @example Say who caused every event
    #   config.event_payload_enricher = lambda do |payload, event_name:, service:|
    #     payload.merge(meta: { actor: Current.user&.id })
    #   end
    attr_accessor :event_payload_enricher

    # The payload an event is emitted with: as built, or as the configured
    # {#event_payload_enricher} returns it.
    #
    # @param payload [Hash] the payload as built
    # @param event_name [Symbol] the event being emitted
    # @param service [Servus::Base, nil] the service emitting it, if one is
    # @return [Hash] the payload to validate and dispatch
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

    # The YAML file, or glob of files, the error catalog is read from. A
    # relative path is taken from {#root}.
    #
    # @return [String]
    #
    # @example One file per domain
    #   config.errors_path = 'config/servus/errors/**/*.yml'
    attr_accessor :errors_path

    # Whether every failure must name a catalogued code.
    #
    # +:open+ (the default) also accepts a failure that names only a kind,
    # such as +failure(kind: :conflict, message: "Account is closed")+.
    # +:strict+ raises {Servus::Errors::UncataloguedError} for those.
    #
    # @return [Symbol] +:open+ or +:strict+
    attr_accessor :error_catalog

    # Which values of a stream are checked against the service's +stream+
    # schema: only the +:first+ (the default), +:all+ of them, or none (+:off+). A service
    # can set its own with +stream_validation+.
    #
    # @return [Symbol]
    attr_accessor :stream_validation

    # The ordered list of routers that resolve invocations for events.
    #
    # The Bus iterates routers in order, collects invocations, deduplicates
    # by key (first wins), and executes. Defaults to +[ClassRouter.new]+
    # which reads +invoke+ declarations from Event classes.
    #
    # @return [Array<Servus::Events::Router>]
    attr_writer :routers

    # @return [Array<Servus::Events::Router>]
    def routers
      @routers || [Servus::Events::ClassRouter.new]
    end

    # Whether external instantiation of services is blocked and instance
    # `#call` methods are automatically privatized.
    #
    # When enabled (default), callers must invoke services via the class
    # method {Servus::Base.call}, which runs argument validation, logging,
    # benchmarking, guards, result validation, and event emission. Calling
    # `MyService.new` or `instance.call` directly raises `NoMethodError`.
    #
    # Disable this if you have existing code that instantiates services
    # directly or otherwise prefer to opt out of the enforcement.
    #
    # @return [Boolean] true to enforce lockdown (default), false to allow
    #   direct instantiation and public instance `#call`
    # @see Servus::Support::Lockdown
    attr_reader :lockdown_enabled

    # Keys whose values are filtered from Servus's service-call argument
    # logging, shown as `[FILTERED]`. Accepts the same notations as
    # ActiveSupport::ParameterFilter (partial-match strings/symbols,
    # regexps, procs).
    #
    # Defaults to `[]` — no filtering. Set the keys you want masked in your
    # initializer; Rails users can simply reuse their app's request-log
    # filtering as the value:
    #
    #   config.log_filter_parameters = Rails.application.config.filter_parameters
    #
    # @return [Array] parameter filter patterns
    attr_reader :log_filter_parameters

    # Sets the log filter list, invalidating the memoized
    # {#parameter_filter}. The list is frozen on assignment — reconfigure
    # by assigning a new list, not by mutating in place.
    #
    # @param value [Array] parameter filter patterns
    # @return [Array] the new value
    def log_filter_parameters=(value)
      @log_filter_parameters = Array(value).dup.freeze
      @parameter_filter      = nil
    end

    # Parameter filter built from {#log_filter_parameters}, memoized until
    # the list is reassigned.
    #
    # @return [ActiveSupport::ParameterFilter]
    def parameter_filter
      @parameter_filter ||= ActiveSupport::ParameterFilter.new(log_filter_parameters)
    end

    # Sets whether lockdown is enforced, immediately re-applying the
    # resulting `.new` visibility to {Servus::Base}.
    #
    # @param value [Boolean] the new lockdown setting
    # @return [Boolean] the new value
    def lockdown_enabled=(value)
      @lockdown_enabled = value
      Servus::Base.apply_lockdown!
    end

    # Initializes a new configuration with default values.
    #
    # @api private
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

  # Returns the singleton configuration instance.
  #
  # @return [Servus::Config] the global configuration object
  #
  # @example
  #   Servus.config.services_dir
  #   # => "app/services"
  def self.config
    @config ||= Config.new
  end

  # The logger Servus writes through.
  #
  # Build a service's own logger from this one rather than replacing it, so
  # the app's appenders and formatting are kept.
  #
  # @return [::Logger]
  #
  # @example A per-service logger that adds a tag (SemanticLogger)
  #   class Treasury::ApplicationService < Servus::Base
  #     self.logger = Servus.logger.tagged(engine: 'treasury')
  #   end
  def self.logger
    Servus::Support::Logger.logger
  end

  # Yields the configuration for modification.
  #
  # @yieldparam config [Servus::Config] the configuration object to modify
  # @return [void]
  #
  # @example
  #   Servus.configure do |config|
  #     config.require_service_result_schema = true
  #   end
  def self.configure
    yield(config)
  end
end
