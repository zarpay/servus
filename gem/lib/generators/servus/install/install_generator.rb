# frozen_string_literal: true

module Servus
  module Generators
    # Sets Servus up in a Rails application.
    #
    # @example
    #   rails g servus:install
    #
    # @example Generated files
    #   config/servus/errors.yml
    #   config/initializers/servus.rb
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path('templates', __dir__)

      # Writes an empty error catalog, with comments showing how to fill it in.
      #
      # @return [void]
      def create_error_catalog
        copy_file 'errors.yml', Servus::Config::DEFAULT_ERRORS_PATH
      end

      # Writes an initializer with the common settings, commented out.
      #
      # @return [void]
      def create_initializer
        copy_file 'servus.rb', 'config/initializers/servus.rb'
      end
    end
  end
end
