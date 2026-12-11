# frozen_string_literal: true

require 'rubocop/servus'
require 'rubocop/rspec/support'
require 'tmpdir'

RSpec.describe RuboCop::Cop::Servus::KnownCode, :config do
  include RuboCop::RSpec::ExpectOffense

  let(:catalog_directory) { Dir.mktmpdir }
  let(:cop_config) { { 'CatalogPaths' => [File.join(catalog_directory, '*.yml')] } }

  before do
    File.write(File.join(catalog_directory, 'codes.yml'), <<~YAML)
      codes:
        record_not_found: { kind: not_found }
        treasury:
          insufficient_funds: { kind: conflict, message: "Not enough gold" }
    YAML
  end

  after { FileUtils.remove_entry(catalog_directory) }

  it 'flags a misspelt code in decline, with a suggestion' do
    expect_offense(<<~RUBY)
      decline(:"treasury.insufficent_funds", data: {})
              ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ `treasury.insufficent_funds` is not a code in the code catalog. Did you mean `treasury.insufficient_funds`?
    RUBY
  end

  it 'flags a group where a full code is needed' do
    expect_offense(<<~RUBY)
      error!(:treasury)
             ^^^^^^^^^ `treasury` is not a code in the code catalog.
    RUBY
  end

  it 'flags an unknown code in a rescue_from use: option' do
    expect_offense(<<~RUBY)
      rescue_from ActiveRecord::RecordNotFound, use: :not_found
                                                     ^^^^^^^^^^ `not_found` is not a code in the code catalog.
    RUBY
  end

  it 'flags an unknown name in a controller handler' do
    expect_offense(<<~RUBY)
      on.decline(:treasury, :ledger) { |reason| render_reason(reason) }
                            ^^^^^^^ `ledger` is not a code or group in the code catalog.
    RUBY
  end

  it 'accepts known codes and groups where each is allowed' do
    expect_no_offenses(<<~RUBY)
      decline(:"treasury.insufficient_funds")
      rescue_from ActiveRecord::RecordNotFound, use: :record_not_found
      on.decline(:treasury) { |reason| reason }
      expect(result).to be_declined(:treasury)
      servus_declined_response(:record_not_found)
    RUBY
  end

  it 'checks nothing when no catalog file exists' do
    FileUtils.rm(File.join(catalog_directory, 'codes.yml'))

    expect_no_offenses(<<~RUBY)
      decline(:anything)
    RUBY
  end
end
