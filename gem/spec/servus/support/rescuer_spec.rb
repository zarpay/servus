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

      it 'fails with the catalog code it names' do
        expect(result).to be_service_failure(:account_frozen).with_message('Account is frozen')
      end

      it 'keeps the exception as the cause' do
        expect(result.error.cause).to be_a(MixinService::CustomError1)
      end
    end

    it 'uses the kind in words for an entry with no message' do
      result = service { rescue_from MixinService::CustomError1, use: :'ledger.unavailable' }.call(error: 1)

      expect(result.error).to have_attributes(kind: :unavailable, message: 'Unavailable')
    end

    context 'when it lists several exception classes' do
      let(:klass) do
        service { rescue_from MixinService::CustomError1, MixinService::CustomError2, use: :account_frozen }
      end

      it 'rescues the first class it lists' do
        expect(klass.call(error: 1)).to be_service_failure(:account_frozen)
      end

      it 'rescues the second class it lists' do
        expect(klass.call(error: 2)).to be_service_failure(:account_frozen)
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

      expect(klass.call(error: 1)).to be_service_failure(:'ledger.unavailable')
    end

    it "is a subclass's before its parent's" do
      parent = service { rescue_from StandardError, use: :account_frozen }
      child  = Class.new(parent) { rescue_from MixinService::CustomError1, use: :'ledger.unavailable' }

      expect(child.call(error: 1)).to be_service_failure(:'ledger.unavailable')
    end
  end

  describe "Servus's own exceptions" do
    let(:catch_all) { service { rescue_from StandardError, use: :account_frozen } }

    it 'lets error! through' do
      klass = Class.new(catch_all) { def call = error!(:account_frozen) }

      expect { klass.call(error: 1) }.to raise_error(Servus::Failure)
    end

    it "lets a called service's invalid arguments through" do
      klass = Class.new(catch_all) { def call = MixinService.call(error: 'one') }

      expect { klass.call(error: 1) }.to raise_error(Servus::InvalidArgumentsError)
    end
  end

  describe 'rescue_from with a block' do
    it 'returns the failure the block chooses' do
      klass = service do
        rescue_from(MixinService::CustomError1) { |e| failure(:'records.invalid', message: "Custom failure: #{e.message}") }
      end

      expect(klass.call(error: 1))
        .to be_service_failure(:'records.invalid').with_message('Custom failure: custom error 1')
    end

    it 'keeps the exception as the cause of the failure' do
      klass = service { rescue_from(MixinService::CustomError1) { failure(:'records.invalid') } }

      expect(klass.call(error: 1).error.cause).to be_a(MixinService::CustomError1)
    end

    it 'can recover with a success' do
      klass = service do
        rescue_from(MixinService::CustomError1) { |e| success({ recovered: true, original_error: e.message }) }
      end

      expect(klass.call(error: 1)).to have_attributes(
        success?: true,
        data: { recovered: true, original_error: 'custom error 1' }
      )
    end

    context 'with a declaration for each exception' do
      let(:klass) do
        service do
          rescue_from(MixinService::CustomError1) { |e| failure(:'records.invalid', message: "Error 1: #{e.message}") }
          rescue_from(MixinService::CustomError2) { |e| failure(:'records.invalid', message: "Error 2: #{e.message}") }
        end
      end

      it 'uses the declaration for the first exception' do
        expect(klass.call(error: 1).error.message).to eq('Error 1: custom error 1')
      end

      it 'uses the declaration for the second exception' do
        expect(klass.call(error: 2).error.message).to eq('Error 2: custom error 2')
      end
    end

    it 'carries data on the error, as failure does inside call' do
      klass = service do
        rescue_from(MixinService::CustomError1) { |e| failure(:account_frozen, data: { reason: e.message }) }
      end

      expect(klass.call(error: 1).error.data.reason).to eq('custom error 1')
    end

    context 'when the block calls failure and goes on' do
      let(:reached) { [] }
      let(:klass) do
        reached = self.reached
        service do
          rescue_from(MixinService::CustomError1) do |_e|
            failure(:account_frozen)
            reached << :after
            success({})
          end
        end
      end

      it 'returns the failure' do
        expect(klass.call(error: 1)).to be_service_failure(:account_frozen)
      end

      it 'ends the block where failure is called, as it ends call' do
        klass.call(error: 1)

        expect(reached).to be_empty
      end
    end

    it 'lets the exception propagate when the block chooses neither success nor failure' do
      klass = service { rescue_from(MixinService::CustomError1) { |_exception| :ignored } }

      expect { klass.call(error: 1) }.to raise_error(MixinService::CustomError1)
    end
  end
end
