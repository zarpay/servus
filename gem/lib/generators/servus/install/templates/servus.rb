# frozen_string_literal: true

# Servus works without configuration. Uncomment what you want to change.
# Docs: https://zarpay.github.io/servus/rails/configuration

Servus.configure do |config|
  # Where the error catalog is read from: a file, or a glob of files.
  # config.errors_path = 'config/servus/errors/**/*.yml'

  # :strict refuses a failure that names only a kind, such as
  # failure(kind: :conflict), so every failure is in the catalog.
  # config.error_catalog = :strict

  # Keeps sensitive arguments out of the service-call log lines.
  # config.log_filter_parameters = Rails.application.config.filter_parameters
end
