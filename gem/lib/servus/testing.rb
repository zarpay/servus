# frozen_string_literal: true

module Servus
  # Testing utilities for Servus services. Requiring +servus/testing+ loads
  # the RSpec helpers, as +servus/testing/rspec+ does. A Minitest suite
  # requires +servus/testing/minitest+ instead.
  #
  # @see Servus::Testing::ResponseBuilders
  # @see Servus::Testing::Matchers
  # @see Servus::Testing::StreamHelpers
  module Testing
  end
end

require_relative 'testing/rspec'
