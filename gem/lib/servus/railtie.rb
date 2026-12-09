# frozen_string_literal: true

require 'rails/railtie'
require_relative 'controller'

module Servus
  # Railtie for Rails integration
  class Railtie < Rails::Railtie
    # A service called with arguments that break its schema is the client's mistake.
    EXCEPTION_STATUSES = { 'Servus::InvalidArgumentsError' => 422 }.freeze

    # Tells Rails the status of each exception Servus raises, so one that
    # reaches Rails unhandled gets the right error page.
    def self.register_statuses
      ActionDispatch::ExceptionWrapper.rescue_responses.merge!(EXCEPTION_STATUSES, Servus::Failure.statuses)
    end

    initializer 'servus.controller' do
      ActiveSupport.on_load(:action_controller) do
        include Servus::Controller
      end
    end

    initializer 'servus.root' do
      Servus.config.root = Rails.root
    end

    # Runs after the application's own initializers, so it sees the path they configure.
    initializer 'servus.watch_error_catalog', after: :load_config_initializers do |app|
      app.config.watchable_files.concat(Servus::Errors.files)
    end

    initializer 'servus.job_async' do
      ActiveSupport.on_load(:active_job) do
        require 'servus/extensions/async/ext'
        Servus::Extensions::Async.install!
      end
    end

    # Services declare `async do ... end` in their class body, so the async
    # extension has to be installed before the first service loads.
    # ActiveJob::Base loads lazily, and in development nothing else may load
    # it before an event or a guard pulls a service in; loading it here runs
    # the hook above. Apps without ActiveJob are left alone.
    initializer 'servus.load_active_job', after: :load_config_initializers do
      require 'active_job/base' if defined?(ActiveJob)
    end

    initializer 'servus.lazily' do
      ActiveSupport.on_load(:active_record) do
        require 'servus/extensions/lazily/ext'
        Servus::Base.extend Servus::Extensions::Lazily::Call
      end
    end

    initializer 'servus.event_logging' do
      Servus::Events::Bus.enable_logging!
    end

    # Load guards and event classes, clear caches on reload
    config.to_prepare do
      # Read the error catalog at boot, and again whenever one of its files changes.
      Servus::Errors.reload!
      Servus::Railtie.register_statuses

      # Load custom guards from guards_dir
      guards_path = Rails.root.join(Servus.config.guards_dir)
      if Dir.exist?(guards_path)
        Dir[File.join(guards_path, '**/*_guard.rb')].each do |file|
          require_dependency file
        end
      end

      Servus::Events::Bus.clear if Rails.env.development?

      # Eager load all event classes
      events_path = Rails.root.join(Servus.config.events_dir)
      Dir[File.join(events_path, '**/*_event.rb')].each do |file|
        require_dependency file
      end

      # Infer and register event names for classes that didn't call event_name explicitly
      Servus::Event.descendants.each(&:ensure_registered!)
    end
  end
end
