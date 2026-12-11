# frozen_string_literal: true

require "open3"

# =============================================================================
# Helpers for the Proving::Tooling specs (spec/proving/tooling)
# =============================================================================
#
#   with_servus_config(logging: false) { ... }  in a describe block: changes
#       Servus.config around each example, and puts every setting back.
#
#   servus_log { ... }  runs the block with a real ActiveSupport::Logger,
#       writing "LEVEL message" lines to a StringIO, and returns the lines.
#       The logger is Servus.config.logger, so every service and event line
#       goes to it, as it would in an app that configures one.
#
#   servus_notifications("call.servus") { ... }  returns the
#       ActiveSupport::Notifications::Event objects sent while the block ran.
#
#   ProvingTooling::AppCopy  a copy of the app in a temporary directory, for
#       specs that run bin/rails commands in their own process.
module ProvingTooling
  module ConfigHelpers
    def with_servus_config(**settings)
      around do |example|
        saved = settings.keys.to_h { |name| [name, Servus.config.public_send(name)] }
        settings.each { |name, value| Servus.config.public_send(:"#{name}=", value) }
        example.run
      ensure
        saved.each { |name, value| Servus.config.public_send(:"#{name}=", value) }
      end
    end
  end

  module Helpers
    def servus_log(level: :debug)
      io = StringIO.new
      logger = ActiveSupport::Logger.new(io)
      logger.level = level
      logger.formatter = ->(severity, _time, _progname, message) { "#{severity} #{message}\n" }

      saved = Servus.config.logger
      Servus.config.logger = logger
      yield
      io.string.lines(chomp: true)
    ensure
      Servus.config.logger = saved
    end

    def servus_notifications(*names, &block)
      events = []
      subscribers = names.map { |name| ActiveSupport::Notifications.subscribe(name) { |event| events << event } }
      block.call
      events
    ensure
      subscribers&.each { |subscriber| ActiveSupport::Notifications.unsubscribe(subscriber) }
    end
  end
end

RSpec.configure do |config|
  config.extend ProvingTooling::ConfigHelpers, file_path: %r{spec/proving/tooling/}
  config.include ProvingTooling::Helpers, file_path: %r{spec/proving/tooling/}
end

module ProvingTooling
  # A copy of this app in a temporary directory, with ../gem linked to the
  # real gem so its Gemfile resolves as this app's does. Commands run there as
  # a developer runs them (bin/rails ..., in their own process), so a spec
  # can generate files, edit code and boot in another environment without
  # touching this app.
  class AppCopy
    SKIPPED = %w[log tmp coverage storage node_modules vendor].freeze

    attr_reader :root

    def initialize
      @base = Dir.mktmpdir("proving-tooling-app")
      @root = File.join(@base, "demo")
      FileUtils.mkdir_p(@root)
      sources = Dir.children(Rails.root).reject { |entry| SKIPPED.include?(entry) || entry.start_with?(".") }
      FileUtils.cp_r(sources.map { |entry| Rails.root.join(entry) }, @root)
      FileUtils.mkdir_p(%w[log tmp storage].map { |dir| File.join(@root, dir) })
      File.symlink(Rails.root.join("../gem").realpath, File.join(@base, "gem"))
    end

    # Runs a command in the copy. Returns [stdout, stderr, status].
    def run(*command, env: {})
      Bundler.with_unbundled_env do
        Open3.capture3({ "RAILS_ENV" => "test", "CI" => nil }.merge(bundle_env, env), *command, chdir: root)
      end
    end

    # Where this app's gems are installed, when Bundler was told: CI installs
    # them into vendor/bundle and records it in .bundle/config, which the copy
    # leaves out.
    def bundle_env
      path = Bundler.settings[:path]
      return {} unless path

      { "BUNDLE_PATH" => File.expand_path(path, Rails.root) }
    end

    # Runs Ruby with bin/rails runner and returns what it printed after
    # "RESULT:", parsed as JSON. Raises with the output if it did not print one.
    def runner(code, env: {})
      script = File.join(@base, "script_#{SecureRandom.hex(4)}.rb")
      File.write(script, code)
      out, err, status = run("bin/rails", "runner", script, env: env)
      line = out.lines.find { |l| l.start_with?("RESULT:") }
      raise "runner declined (#{status.exitstatus}):\n#{out}\n#{err}" unless line

      JSON.parse(line.delete_prefix("RESULT:"))
    end

    def path(relative) = File.join(root, relative)
    def read(relative) = File.read(path(relative))

    def write(relative, content)
      FileUtils.mkdir_p(File.dirname(path(relative)))
      File.write(path(relative), content)
    end

    def remove!
      FileUtils.rm_rf(@base)
    end
  end
end
