# frozen_string_literal: true

require 'rails/railtie'
require_relative 'controller'

module Servus
  # Hooks Servus into a Rails application. Rails loads it when the gem is
  # required in an app: it adds the controller helpers, the async and lazily
  # extensions, the rake tasks, and reloads the error catalog and event
  # classes whenever the app's code reloads.
  class Railtie < Rails::Railtie
    # A service called with arguments that break its schema is the client's mistake.
    EXCEPTION_STATUSES = { 'Servus::InvalidArgumentsError' => 422 }.freeze

    class << self
      # Tells Rails the status of each exception Servus raises, so one that
      # reaches Rails unhandled gets the right error page.
      #
      # @return [void]
      def register_statuses
        ActionDispatch::ExceptionWrapper.rescue_responses.merge!(EXCEPTION_STATUSES, Servus::Failure.statuses)
      end

      # Registers every loaded Event class under its event name, inferring
      # the name for a class that didn't call +event_name+. A class left over
      # from before a reload still answers to its name, but no longer owns
      # the constant, so it is skipped.
      #
      # Safe to run more than once: Rails can prepare the app twice for one
      # reload, as the console's +reload!+ does.
      #
      # @return [void]
      def register_events
        Servus::Event.descendants.each do |event|
          next if event.name.nil?
          next unless event.name.safe_constantize.equal?(event)

          if event.event_name
            Servus::Events::Bus.register_event(event.event_name, event)
          else
            event.ensure_registered!
          end
        end
      end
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

    rake_tasks do
      load File.expand_path('tasks/servus.rake', __dir__)
    end

    initializer 'servus.job_async' do
      ActiveSupport.on_load(:active_job) do
        require 'servus/extensions/async'
        Servus::Extensions::Async.install!
      end
    end

    # Services declare `async do ... end` in their class body, so the async
    # extension has to be installed before the first service loads.
    # ActiveJob::Base loads lazily, and in development nothing else may load
    # it before an event pulls a service in; loading it here runs
    # the hook above. Apps without ActiveJob are left alone.
    initializer 'servus.load_active_job', after: :load_config_initializers do
      require 'active_job/base' if defined?(ActiveJob)
    end

    initializer 'servus.lazily' do
      ActiveSupport.on_load(:active_record) do
        require 'servus/extensions/lazily'
        Servus::Extensions::Lazily.install!
      end
    end

    # Runs at boot, and again before each request after the app's code has
    # reloaded in development.
    config.to_prepare do
      # Read the error catalog at boot, and again whenever one of its files changes.
      Servus::Errors.reload!
      Servus::Railtie.register_statuses

      # Forget events registered by classes that reloading has replaced, in
      # any environment that reloads. The live classes register again below.
      Servus::Events::Bus.clear

      # Load every event class, so each one's +enqueue+ subscriptions are
      # registered before anything emits.
      events_path = Rails.root.join(Servus.config.events_dir)
      Dir[File.join(events_path, '**/*_event.rb')].each do |file|
        require_dependency file
      end

      Servus::Railtie.register_events
    end
  end
end
