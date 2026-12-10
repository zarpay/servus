# frozen_string_literal: true

# Boots a minimal Rails application, so request specs exercise Servus through
# the real controller stack: routing, the Railtie, rendering and status codes.

require 'spec_helper'
require 'rails'
require 'action_controller/railtie'
require 'servus/railtie'

module ServusSpecApp
  class Application < Rails::Application
    config.root            = File.expand_path('spec_support/rails_app', __dir__)
    config.eager_load      = false
    config.secret_key_base = 'servus-spec'
    config.hosts.clear
    config.logger                          = Logger.new(nil)
    config.action_dispatch.show_exceptions = :none
  end
end

Rails.application.initialize!

require 'rspec/rails'
