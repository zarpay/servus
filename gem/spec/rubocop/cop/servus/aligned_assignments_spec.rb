# frozen_string_literal: true

require 'rubocop'
require 'rubocop/rspec/support'
require_relative '../../../../rubocop/cop/servus/aligned_assignments'

RSpec.describe RuboCop::Cop::Servus::AlignedAssignments, :config do
  include RuboCop::RSpec::ExpectOffense

  it 'aligns the operators of consecutive assignments' do
    expect_offense(<<~RUBY)
      name = 'Ada'
           ^ Align the operators of consecutive assignments.
      email_address = 'ada@example.com'
    RUBY

    expect_correction(<<~RUBY)
      name          = 'Ada'
      email_address = 'ada@example.com'
    RUBY
  end

  it 'lines up the = of compound operators' do
    expect_offense(<<~RUBY)
      @entries = {}
               ^ Align the operators of consecutive assignments.
      @generation += 1
    RUBY

    expect_correction(<<~RUBY)
      @entries     = {}
      @generation += 1
    RUBY
  end

  it 'aligns attribute, index and multiple assignments' do
    expect_offense(<<~RUBY)
      response.status = 200
      headers['Type'] = 'text'
      @key, *@rest = parts
                   ^ Align the operators of consecutive assignments.
    RUBY

    expect_correction(<<~RUBY)
      response.status = 200
      headers['Type'] = 'text'
      @key, *@rest    = parts
    RUBY
  end

  it 'takes one space for a lone assignment' do
    expect_offense(<<~RUBY)
      subscriber = new
      subscribe(subscriber)
      @attached  = true
                 ^ Use one space before the operator of a lone assignment.
    RUBY

    expect_correction(<<~RUBY)
      subscriber = new
      subscribe(subscriber)
      @attached = true
    RUBY
  end

  it 'ends a group at a blank line' do
    expect_no_offenses(<<~RUBY)
      a = 1

      long_name = 2
    RUBY
  end

  it 'does not compare an assignment with one inside a block' do
    expect_no_offenses(<<~RUBY)
      resolved = yield
      @mutex.synchronize { @entries[ref] = resolved }
    RUBY
  end

  it 'does not continue a group after a multi-line assignment' do
    expect_no_offenses(<<~RUBY)
      users = [
        1
      ]
      data = wrap(users)
    RUBY
  end
end
