# frozen_string_literal: true

require_relative 'lib/servus/version'

Gem::Specification.new do |spec|
  spec.name    = 'servus'
  spec.version = Servus::VERSION
  spec.authors = ['Sebastian Scholl']
  spec.email   = ['sebscholl@gmail.com']

  spec.license     = 'MIT'
  spec.homepage    = 'https://github.com/zarpay/servus'
  spec.summary     = 'A gem for managing service objects.'
  spec.description = 'Servus is a Ruby gem that provides a structured way to create and manage service objects, promoting clean code architecture and separation of concerns in your applications.'

  spec.required_ruby_version = '>= 3.3.0'

  spec.metadata['allowed_push_host'] = 'https://rubygems.org'
  spec.metadata['source_code_uri']   = 'https://github.com/zarpay/servus'
  spec.metadata['changelog_uri']     = 'https://github.com/zarpay/servus/blob/main/CHANGELOG.md'
  spec.metadata['rubygems_mfa_required'] = 'true'

  # The RuboCop plugin in lib/rubocop/servus.rb. RuboCop loads it; the runtime never does.
  spec.metadata['default_lint_roller_plugin'] = 'RuboCop::Servus::Plugin'

  spec.files = Dir.glob("lib/**/*").reject { |path| File.directory?(path) }

  spec.bindir = 'exe'
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']

  # Uncomment to register a new dependency of your gem
  spec.add_dependency 'activesupport', '>= 8.0'
  spec.add_dependency 'json_schemer', '>= 2.0'

  # For more information and examples about making a new gem, check out our
  # guide at: https://bundler.io/guides/creating_gem.html
  spec.add_development_dependency 'actionpack', '>= 8.0'
end
