# frozen_string_literal: true

require 'rubocop'
require 'rubocop/rspec/support'
require_relative '../../../../rubocop/cop/servus/methods_in_own_file'

RSpec.describe RuboCop::Cop::Servus::MethodsInOwnFile, :config do
  include RuboCop::RSpec::ExpectOffense

  it 'registers a method added to another module' do
    expect_offense(<<~RUBY, 'lib/servus/context.rb')
      module Servus
        def self.with_context; end
        ^^^ Define methods of `Servus` in its own file, servus.rb, not here.
      end
    RUBY
  end

  it 'accepts methods in the module the file is named after' do
    expect_no_offenses(<<~RUBY, 'lib/servus.rb')
      module Servus
        class << self
          def config; end
        end
      end
    RUBY
  end

  it "accepts methods in a module nested inside the file's module" do
    expect_no_offenses(<<~RUBY, 'lib/servus/support/rescuer.rb')
      module Servus
        module Support
          module Rescuer
            module ClassMethods
              def rescue_from; end
            end
          end
        end
      end
    RUBY
  end

  it 'accepts methods in a class' do
    expect_no_offenses(<<~RUBY, 'lib/servus/errors/exceptions.rb')
      module Servus
        module Errors
          class UnknownCodeError < StandardError
            def self.for(name); end
          end
        end
      end
    RUBY
  end

  it 'accepts methods in a block' do
    expect_no_offenses(<<~RUBY, 'lib/servus/errors/entry.rb')
      module Servus
        module Errors
          Entry = Struct.new(:code) do
            def data_schema; end
          end
        end
      end
    RUBY
  end
end
