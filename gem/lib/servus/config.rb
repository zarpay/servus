# frozen_string_literal: true

module Servus
  # Global settings for Servus. Read them through {Servus.config} and change
  # them in a {Servus.configure} block.
  #
  # @example
  #   Servus.configure do |config|
  #     config.require_service_result_schema = true
  #   end
  class Config
    # Where the code catalog is read from, when no path is configured.
    DEFAULT_CODES_PATH = 'config/servus/codes/**/*.yml'

    # Where event classes live. Defaults to +"app/events"+.
    #
    # @return [String]
    attr_accessor :events_dir

    # Where services live. Defaults to +"app/services"+.
    #
    # @return [String]
    attr_accessor :services_dir

    # Where generators write guard classes. Defaults to +"app/guards"+.
    #
    # @return [String]
    attr_accessor :guards_dir

    # Where generators write specs. Defaults to +"spec"+.
    #
    # @return [String]
    attr_accessor :tests_dir

    # Whether a service without a result schema raises
    # {Servus::SchemaRequiredError} when it completes. Defaults to +false+.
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

    # Whether Servus writes its log lines: one as a call starts, one as it
    # completes or declines, and one for each stream and event. Defaults to
    # +true+. Turn it off when the application logs or traces from the
    # +call.servus+, +stream.servus+ and +emit.servus+ notifications itself.
    #
    # @return [Boolean]
    attr_accessor :logging

    # The context to run in where none was carried: a lambda that takes no
    # arguments and returns a Hash for {Servus.with_context}: +actor+, an
    # optional +correlation_id+, and any other attributes.
    #
    # It runs at the two places work starts:
    #
    # - around a controller action, after the +before_action+ callbacks. The
    #   request id is the correlation id.
    # - around a Servus job's +perform+, when the job was enqueued outside any
    #   context, as a scheduled job or one enqueued from a console is. The
    #   job id is the correlation id.
    #
    # It runs inside the controller or the job, so it can use that object's
    # methods as well as +Current+. A job enqueued in a context carries it,
    # and the lambda does not run for it. Unset by default.
    #
    # @example
    #   config.default_context = -> { { actor: Current.user&.to_global_id&.to_s, tenant_id: Current.tenant&.id } }
    #
    # @return [Proc, nil]
    attr_accessor :default_context

    # A lambda that says who is acting right now, for an application where
    # that changes while work is under way: a job that takes on the tenant
    # named in its arguments, a run that begins acting as an agent. It
    # returns the Hash +Servus.with_context+ takes, and Servus lays it over
    # the current context at the two places the context leaves the work:
    #
    # - as an event is emitted, so its metadata says it. It runs inside the
    #   emitting service, or the event class for +Event.emit+.
    # - as a Servus job is made, so the job carries it. It runs inside the job.
    #
    # A value it returns as +nil+ leaves the current context's as it is.
    # Unset by default.
    #
    # @example
    #   config.live_context = -> { { actor: Current.actor&.to_global_id&.to_s, tenant_id: Current.tenant&.id } }
    #
    # @return [Proc, nil]
    attr_accessor :live_context

    # @param value [String, Pathname]
    attr_writer :root

    # The YAML file, or glob of files, the code catalog is read from,
    # relative to {#root}. Defaults to {DEFAULT_CODES_PATH}.
    #
    # @return [String]
    attr_accessor :codes_path

    # Which values of a stream are checked against the service's +stream+
    # schema: only the +:first+ (the default), +:all+ of them, or none (+:off+). A service
    # can set its own with +stream_validation+.
    #
    # @return [Symbol]
    attr_reader :stream_validation

    # The routers that resolve which services an event enqueues, in order.
    # Defaults to one {Servus::Events::ClassRouter}.
    #
    # @return [Array<Servus::Events::Router>]
    attr_writer :routers

    # Keys whose values are logged as +[FILTERED]+ in service arguments, in
    # any notation ActiveSupport::ParameterFilter accepts. Defaults to +[]+.
    #
    # @return [Array]
    attr_reader :log_filter_parameters

    def initialize
      set_default_directories
      @require_service_result_schema = false
      @require_event_payload_schema  = false
      @log_filter_parameters         = [].freeze
      @codes_path                    = DEFAULT_CODES_PATH
      @stream_validation             = :first
      @logging                       = true
    end

    # The directory relative paths are taken from: the application root in
    # Rails, and otherwise the working directory unless one is set.
    #
    # @return [String]
    def root
      (@root || Dir.pwd).to_s
    end

    # @return [Array<Servus::Events::Router>]
    def routers
      @routers || [Servus::Events::ClassRouter.new]
    end

    # @param mode [Symbol] +:first+, +:all+ or +:off+
    # @raise [ArgumentError] for any other value
    def stream_validation=(mode)
      @stream_validation = Stream.checked_validation_mode(mode)
    end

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

    private

    # Where the generators put new files, matching a standard Rails app.
    def set_default_directories
      @services_dir = 'app/services'
      @events_dir   = 'app/events'
      @guards_dir   = 'app/guards'
      @tests_dir    = 'spec'
    end
  end
end
