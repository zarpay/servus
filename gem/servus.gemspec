# frozen_string_literal: true

require_relative 'lib/servus/version'

Gem::Specification.new do |spec|
  spec.name    = 'servus'
  spec.version = Servus::VERSION
  spec.authors = ['Sebastian Scholl']
  spec.email   = ['sebscholl@gmail.com']

  spec.license     = 'MIT'
  spec.homepage    = 'https://github.com/zarpay/servus'
  spec.summary     = 'A disciplined service-object pattern for Ruby and Rails.'
  spec.description = 'Servus gives every service the same shape: arguments declared in a JSON Schema, one ' \
                     'entry point, and a response that either completed with data or declined with a ' \
                     'reason from a code catalog. Guards, events, background jobs, streaming and ' \
                     'controller helpers are opt-in layers on top.'

  spec.required_ruby_version = '>= 3.3.0'

  spec.metadata['allowed_push_host']     = 'https://rubygems.org'
  spec.metadata['source_code_uri']       = 'https://github.com/zarpay/servus'
  spec.metadata['documentation_uri']     = 'https://zarpay.github.io/servus'
  spec.metadata['changelog_uri']         = 'https://github.com/zarpay/servus/blob/main/CHANGELOG.md'
  spec.metadata['bug_tracker_uri']       = 'https://github.com/zarpay/servus/issues'
  spec.metadata['rubygems_mfa_required'] = 'true'

  # The RuboCop plugin in lib/rubocop/servus.rb. RuboCop loads it; the runtime never does.
  spec.metadata['default_lint_roller_plugin'] = 'RuboCop::Servus::Plugin'

  spec.files         = Dir.glob('lib/**/*').reject { |path| File.directory?(path) } + ['LICENSE.txt']
  spec.require_paths = ['lib']

  spec.add_dependency 'activesupport', '>= 8.1'
  spec.add_dependency 'json_schemer', '>= 2.0', '< 3'
end
