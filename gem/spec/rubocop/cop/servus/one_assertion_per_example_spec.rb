# frozen_string_literal: true

require 'rubocop'
require 'rubocop/rspec/support'
require_relative '../../../../rubocop/cop/servus/one_assertion_per_example'

RSpec.describe RuboCop::Cop::Servus::OneAssertionPerExample, :config do
  include RuboCop::RSpec::ExpectOffense

  it 'accepts an example with one expect' do
    expect_no_offenses(<<~RUBY)
      it 'has the code' do
        expect(reason.code).to eq(:not_found)
      end
    RUBY
  end

  it 'registers an example with two expects' do
    expect_offense(<<~RUBY)
      it 'builds the reason' do
      ^^ Make exactly one assertion per example (found 2).
        expect(reason.code).to eq(:not_found)
        expect(reason.kind).to eq(:not_found)
      end
    RUBY
  end

  it 'registers an example with no assertion' do
    expect_offense(<<~RUBY)
      it 'runs' do
      ^^ Make exactly one assertion per example (found 0).
        service.call
      end
    RUBY
  end

  it 'counts an expect nested in another as part of it' do
    expect_no_offenses(<<~RUBY)
      it 'raises' do
        expect { expect(x).to eq(1) }.to raise_error(StandardError)
      end
    RUBY
  end

  it 'counts is_expected' do
    expect_no_offenses(<<~RUBY)
      it { is_expected.to be_completed }
    RUBY
  end

  it 'counts expect_offense and its expect_correction as one assertion' do
    expect_no_offenses(<<~RUBY)
      it 'corrects' do
        expect_offense(source)
        expect_correction(corrected)
      end
    RUBY
  end
end
