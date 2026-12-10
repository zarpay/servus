# frozen_string_literal: true

# Globals
require 'active_support'
require 'active_support/core_ext/class/attribute'
require 'active_support/core_ext/class/subclasses'
require 'active_support/core_ext/hash/indifferent_access'
require 'active_support/core_ext/object/deep_dup'
require 'active_support/core_ext/object/json'
require 'active_support/core_ext/string/inflections'
require 'active_support/i18n'
# Servus namespace, and the entry points an application calls on it.
module Servus
  class << self
    # @return [Servus::Config] the global configuration
    def config
      @config ||= Config.new
    end

    # @yieldparam config [Servus::Config]
    #
    # @example
    #   Servus.configure do |config|
    #     config.require_service_result_schema = true
    #   end
    def configure
      yield(config)
    end

    # The logger Servus writes through: {Config#logger}, +Rails.logger+, or a
    # +$stdout+ logger.
    #
    # @return [::Logger]
    def logger
      Support::Logger.logger
    end

    # @return [Servus::Context] the context code runs in now
    def context
      Context.current
    end

    # Runs the block with +actor+ and +attributes+ for every service it calls,
    # every event they emit and every job they enqueue. Attributes are merged
    # with the ones around the block; the actor replaces the one around it.
    #
    # Everything in the block shares one correlation id: +correlation_id+ when
    # given (a request id, say), else the one around it, else a new one.
    #
    # The values travel with jobs, so keep them to data ActiveJob can
    # serialize: an id or a GlobalID string, not a record.
    #
    # @param actor [Object, nil] who is acting
    # @param correlation_id [String, nil]
    # @param attributes [Hash] the application's own values
    # @return [Object] what the block returns
    def with_context(...)
      Context.enter(...)
    end

    # Everything Servus knows about the application's loaded services, events,
    # guards and error catalog.
    #
    # @return [Hash]
    # @see Servus::Manifest
    def manifest
      Manifest.new.to_h
    end
  end
end

# Railtie
require_relative 'servus/railtie' if defined?(Rails::Railtie)

# Config
require_relative 'servus/config'
require_relative 'servus/context'

# Schema
require_relative 'servus/schema/errors'
require_relative 'servus/schema/cache'
require_relative 'servus/schema/path'
require_relative 'servus/schema/ref'
require_relative 'servus/schema/declaration'
require_relative 'servus/schema/compiler'
require_relative 'servus/schema'

# Support
require_relative 'servus/support/logger'
require_relative 'servus/support/log_subscriber'
require_relative 'servus/support/data_object'
require_relative 'servus/exceptions'
require_relative 'servus/failure'
require_relative 'servus/errors'
require_relative 'servus/response'
require_relative 'servus/stream'
require_relative 'servus/support/outcomes'
require_relative 'servus/schema/validator'
require_relative 'servus/support/rescuer'
require_relative 'servus/support/instrumentation'
require_relative 'servus/support/lockdown'
require_relative 'servus/support/arguments'

# Events
require_relative 'servus/events/errors'
require_relative 'servus/events/bus'
require_relative 'servus/events/metadata'
require_relative 'servus/events/emitter'
require_relative 'servus/event'

# Routing
require_relative 'servus/events/router'
require_relative 'servus/events/invocation'
require_relative 'servus/events/class_router'

# Guards
require_relative 'servus/guard'

# The errors of the extensions, which load later with ActiveJob and
# ActiveRecord. A service can name them in rescue_from before then.
require_relative 'servus/extensions/async/errors'
require_relative 'servus/extensions/lazily/errors'

# Core
require_relative 'servus/version'
require_relative 'servus/call'
require_relative 'servus/base'
require_relative 'servus/manifest'

Servus::Support::LogSubscriber.attach!
