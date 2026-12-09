# frozen_string_literal: true

module Servus
  # Testing utilities for Servus services.
  #
  # @see Servus::Testing::ResponseBuilders
  # @see Servus::Testing::Matchers
  # @see Servus::Testing::StreamHelpers
  module Testing
  end
end

require_relative 'testing/response_builders'
require_relative 'testing/matchers'
require_relative 'testing/stream_helpers'
