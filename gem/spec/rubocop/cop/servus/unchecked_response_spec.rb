# frozen_string_literal: true

require 'rubocop/servus'
require 'rubocop/rspec/support'

RSpec.describe RuboCop::Cop::Servus::UncheckedResponse, :config do
  include RuboCop::RSpec::ExpectOffense

  let(:cop_config) { { 'ServicePattern' => 'Service\z' } }

  it 'flags data read straight off a service call' do
    expect_offense(<<~RUBY)
      Treasury::Open::Service.call(house: house).data
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Check `completed?` before reading `data`. A declined response has none.
    RUBY
  end

  it 'accepts data read from a checked response' do
    expect_no_offenses(<<~RUBY)
      result = Treasury::Open::Service.call(house: house)
      result.data if result.completed?
    RUBY
  end

  it 'accepts a call on a receiver that is not a service' do
    expect_no_offenses(<<~RUBY)
      ApiClient.call(path).data
    RUBY
  end
end
