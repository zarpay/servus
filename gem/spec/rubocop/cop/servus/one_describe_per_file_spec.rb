# frozen_string_literal: true

require 'rubocop'
require 'rubocop/rspec/support'
require_relative '../../../../rubocop/cop/servus/one_describe_per_file'

RSpec.describe RuboCop::Cop::Servus::OneDescribePerFile, :config do
  include RuboCop::RSpec::ExpectOffense

  it 'accepts one top-level describe' do
    expect_no_offenses(<<~RUBY)
      RSpec.describe Servus::Base do
        it { is_expected.to be_a(Class) }
      end
    RUBY
  end

  it 'registers a second top-level describe' do
    expect_offense(<<~RUBY)
      RSpec.describe Servus::Base do; end
      RSpec.describe Servus::Guard do; end
      ^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Define exactly one top-level `describe` per spec file (found 2).
    RUBY
  end

  it 'registers a top-level class' do
    expect_offense(<<~RUBY)
      class FakeUser; end
      ^^^^^ Don't define top-level classes or modules in a spec file; put them inside the describe or in spec/spec_support/.
      RSpec.describe Servus::Base do; end
    RUBY
  end

  it 'accepts classes inside the describe' do
    expect_no_offenses(<<~RUBY)
      RSpec.describe Servus::Base do
        before { stub_const('FakeUser', Class.new) }
      end
    RUBY
  end
end
