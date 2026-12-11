# frozen_string_literal: true

# The Minitest suite: it proves Servus::Testing::Minitest with Minitest
# itself, as a Minitest app would use it.
require 'minitest/autorun'
require 'active_job'
require 'active_job/base'

require 'servus'
require 'servus/extensions/async'
require 'servus/testing/minitest'

Servus::Extensions::Async.install!
Servus.config.codes_path = File.expand_path('../spec/fixtures/codes.yml', __dir__)

ActiveJob::Base.queue_adapter = :test
ActiveJob::Base.logger        = Logger.new(nil)
Servus.config.logging         = false
