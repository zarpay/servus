# frozen_string_literal: true

require 'spec_helper'

RSpec.describe Servus::Support::Rescuer do
  # A standard service to be extended
  class MixinService < Servus::Base
    class CustomError1 < StandardError; end
    class CustomError2 < StandardError; end

    schema arguments: {
      type: 'object',
      required: %w[error],
      properties: {
        error: { type: 'integer' }
      }
    }

    def call
      if error == 1
        a_method_that_raises_custom_error
      else
        another_method_that_raises_custom_error
      end
    end

    def a_method_that_raises_custom_error
      raise StandardError
    rescue StandardError
      raise CustomError1, 'custom error 1'
    end

    def another_method_that_raises_custom_error
      raise StandardError
    rescue StandardError
      raise CustomError2, 'custom error 2'
    end
  end

  def service(&)
    Class.new(MixinService, &)
  end

  describe 'rescue_from with use:' do
    context 'when the listed exception is raised' do
      subject(:result) { service { rescue_from MixinService::CustomError1, use: :account_frozen }.call(error: 1) }

      it 'declines with the catalog code it names' do
        expect(result).to be_declined(:account_frozen).with_message('Account is frozen')
      end

      it 'keeps the exception as the cause' do
        expect(result.reason.cause).to be_a(MixinService::CustomError1)
      end
    end

    it 'uses the kind in words for an entry with no message' do
      result = service { rescue_from MixinService::CustomError1, use: :'ledger.unavailable' }.call(error: 1)

      expect(result.reason).to have_attributes(kind: :unavailable, message: 'Unavailable')
    end

    context 'when it lists several exception classes' do
      let(:klass) do
        service { rescue_from MixinService::CustomError1, MixinService::CustomError2, use: :account_frozen }
      end

      it 'rescues the first class it lists' do
        expect(klass.call(error: 1)).to be_declined(:account_frozen)
      end

      it 'rescues the second class it lists' do
        expect(klass.call(error: 2)).to be_declined(:account_frozen)
      end
    end

    it 'lets an exception it does not list propagate' do
      klass = service { rescue_from MixinService::CustomError1, use: :account_frozen }

      expect { klass.call(error: 2) }.to raise_error(MixinService::CustomError2)
    end

    it 'refuses a declaration with neither use: nor a block' do
      expect { service { rescue_from MixinService::CustomError1 } }
        .to raise_error(ArgumentError, /needs use: with a code, or a block/)
    end
  end

  describe 'which declaration answers' do
    it 'is the last one that covers the exception' do
      klass = service do
        rescue_from StandardError, use: :account_frozen
        rescue_from MixinService::CustomError1, use: :'ledger.unavailable'
      end

      expect(klass.call(error: 1)).to be_declined(:'ledger.unavailable')
    end

    it "is a subclass's before its parent's" do
      parent = service { rescue_from StandardError, use: :account_frozen }
      child  = Class.new(parent) { rescue_from MixinService::CustomError1, use: :'ledger.unavailable' }

      expect(child.call(error: 1)).to be_declined(:'ledger.unavailable')
    end
  end

  describe "Servus's own exceptions" do
    let(:catch_all) { service { rescue_from StandardError, use: :account_frozen } }

    it 'lets error! through' do
      klass = Class.new(catch_all) { def call = error!(:account_frozen) }

      expect { klass.call(error: 1) }.to raise_error(Servus::Error)
    end

    it "lets a called service's invalid arguments through" do
      klass = Class.new(catch_all) { def call = MixinService.call(error: 'one') }

      expect { klass.call(error: 1) }.to raise_error(Servus::InvalidArgumentsError)
    end
  end

  describe 'rescue_from with a block' do
    it 'returns the decline the block chooses' do
      klass = service do
        rescue_from(MixinService::CustomError1) { |e| decline(:'records.invalid', message: "Custom decline: #{e.message}") }
      end

      expect(klass.call(error: 1))
        .to be_declined(:'records.invalid').with_message('Custom decline: custom error 1')
    end

    it 'keeps the exception as the cause of the decline' do
      klass = service { rescue_from(MixinService::CustomError1) { decline(:'records.invalid') } }

      expect(klass.call(error: 1).reason.cause).to be_a(MixinService::CustomError1)
    end

    it 'can recover with a completion' do
      klass = service do
        rescue_from(MixinService::CustomError1) { |e| complete({ recovered: true, original_error: e.message }) }
      end

      expect(klass.call(error: 1)).to have_attributes(
        completed?: true,
        data: { recovered: true, original_error: 'custom error 1' }
      )
    end

    context 'with a declaration for each exception' do
      let(:klass) do
        service do
          rescue_from(MixinService::CustomError1) { |e| decline(:'records.invalid', message: "Error 1: #{e.message}") }
          rescue_from(MixinService::CustomError2) { |e| decline(:'records.invalid', message: "Error 2: #{e.message}") }
        end
      end

      it 'uses the declaration for the first exception' do
        expect(klass.call(error: 1).reason.message).to eq('Error 1: custom error 1')
      end

      it 'uses the declaration for the second exception' do
        expect(klass.call(error: 2).reason.message).to eq('Error 2: custom error 2')
      end
    end

    it 'carries data on the reason, as decline does inside call' do
      klass = service do
        rescue_from(MixinService::CustomError1) { |e| decline(:account_frozen, data: { reason: e.message }) }
      end

      expect(klass.call(error: 1).reason.data.reason).to eq('custom error 1')
    end

    context 'when the block calls decline and goes on' do
      let(:reached) { [] }
      let(:klass) do
        reached = self.reached
        service do
          rescue_from(MixinService::CustomError1) do |_e|
            decline(:account_frozen)
            reached << :after
            complete({})
          end
        end
      end

      it 'returns the decline' do
        expect(klass.call(error: 1)).to be_declined(:account_frozen)
      end

      it 'ends the block where decline is called, as it ends call' do
        klass.call(error: 1)

        expect(reached).to be_empty
      end
    end

    it 'lets the exception propagate when the block chooses neither complete nor decline' do
      klass = service { rescue_from(MixinService::CustomError1) { |_exception| :ignored } }

      expect { klass.call(error: 1) }.to raise_error(MixinService::CustomError1)
    end
  end
end
