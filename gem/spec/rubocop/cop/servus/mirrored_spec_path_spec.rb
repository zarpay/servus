# frozen_string_literal: true

require 'rubocop'
require 'rubocop/rspec/support'
require_relative '../../../../rubocop/cop/servus/mirrored_spec_path'

RSpec.describe RuboCop::Cop::Servus::MirroredSpecPath, :config do
  include RuboCop::RSpec::ExpectOffense

  let(:root) { File.expand_path('../../../..', __dir__) }

  def spec_path(path) = File.join(root, path)

  it 'accepts a spec that mirrors its lib file and describes its constant' do
    expect_no_offenses(<<~RUBY, spec_path('spec/servus/errors/catalog_spec.rb'))
      RSpec.describe Servus::Errors::Catalog do; end
    RUBY
  end

  it 'accepts a spec split by aspect' do
    expect_no_offenses(<<~RUBY, spec_path('spec/servus/base_events_spec.rb'))
      RSpec.describe Servus::Base, 'event emission' do; end
    RUBY
  end

  it 'accepts a spec of a file outside lib' do
    expect_no_offenses(<<~RUBY, spec_path('spec/rubocop/cop/servus/mirrored_spec_path_spec.rb'))
      RSpec.describe RuboCop::Cop::Servus::MirroredSpecPath do; end
    RUBY
  end

  it 'registers a spec that mirrors no file' do
    expect_offense(<<~RUBY, spec_path('spec/servus/nothing_here_spec.rb'))
      RSpec.describe Servus::Base do; end
      ^{} spec/servus/nothing_here_spec.rb doesn't mirror a file: expected lib/servus/nothing_here.rb, or a file its name starts with, to exist.
    RUBY
  end

  it 'registers a describe that names another constant' do
    expect_offense(<<~RUBY, spec_path('spec/servus/errors/catalog_spec.rb'))
      RSpec.describe 'the catalog' do; end
                     ^^^^^^^^^^^^^ Describe the constant lib/servus/errors/catalog.rb is named after: expected one ending in `Catalog`.
    RUBY
  end
end
