# frozen_string_literal: true

require 'rubocop/servus'
require 'rubocop/rspec/support'

RSpec.describe RuboCop::Cop::Servus::NoInitialize, :config do
  include RuboCop::RSpec::ExpectOffense

  let(:cop_config) { { 'BaseClasses' => %w[Servus::Base ApplicationService] } }

  it 'flags initialize in a class inheriting a base class' do
    expect_offense(<<~RUBY)
      class Open < ApplicationService
        def initialize(house:)
        ^^^^^^^^^^^^^^^^^^^^^^ Declare arguments in `schema arguments:`. Servus builds `initialize` from it.
          @house = house
        end
      end
    RUBY
  end

  it 'flags initialize in a class inheriting a Service' do
    expect_offense(<<~RUBY)
      class Open < Treasury::Open::Service
        def initialize; end
        ^^^^^^^^^^^^^^^^^^^ Declare arguments in `schema arguments:`. Servus builds `initialize` from it.
      end
    RUBY
  end

  it 'accepts initialize in a plain class' do
    expect_no_offenses(<<~RUBY)
      class AddressResolver
        def initialize(address)
          @address = address
        end
      end
    RUBY
  end

  it 'accepts initialize in a class nested inside a service' do
    expect_no_offenses(<<~RUBY)
      class Open < ::Servus::Base
        class Row
          def initialize(cells)
            @cells = cells
          end
        end
      end
    RUBY
  end
end
