# frozen_string_literal: true

module Servus
  module Helpers
    # Rails controller helper methods for service integration.
    #
    # Provides convenient methods for calling services from controllers and
    # handling their responses. Automatically included in ActionController::Base
    # when Servus is loaded in a Rails application.
    #
    # @example Including in a controller
    #   class ApplicationController < ActionController::Base
    #     include Servus::Helpers::ControllerHelpers
    #   end
    #
    # @see #run_service
    # @see #render_service_error
    module ControllerHelpers
      # Executes a service and handles success/failure automatically.
      #
      # On success, stores the result in @result for use in views.
      # On failure, renders the error as JSON with the appropriate HTTP status.
      #
      # @param klass [Class] service class to execute (must inherit from {Servus::Base})
      # @param params [Hash] keyword arguments to pass to the service
      # @return [Servus::Response, nil] the service result, or nil if error rendered
      #
      # @example Basic usage
      #   class UsersController < ApplicationController
      #     def create
      #       run_service Services::CreateUser::Service, user_params
      #     end
      #   end
      #
      # @see #render_service_error
      # @see Servus::Base.call
      def run_service(klass, params)
        @result = klass.call(**params)
        render_service_error(@result.error) unless @result.success?
      end

      # Renders a service error as JSON: the error's +to_h+ under +error+,
      # with the HTTP status of its kind. Override it to change the format.
      #
      # @param error [Servus::Error]
      # @return [void]
      def render_service_error(error)
        render json: { error: error.to_h }, status: Servus::Errors.catalog.kinds.status(error.kind)
      end
    end
  end
end
