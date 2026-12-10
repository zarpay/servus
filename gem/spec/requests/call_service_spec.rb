# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'call_service', type: :request do
  before(:all) do
    Rails.application.routes.draw do
      post 'transfers/:action_name', to: 'call_service_spec_transfers#run'
    end
  end

  after(:all) { Rails.application.reload_routes! }

  # A service that fails with the code it is given, or succeeds.
  before do
    stub_const(
      'Treasury::TransferGold',
      Class.new(Servus::Base) do
        def initialize(amount: 50, failing_with: nil)
          @amount       = amount.to_i
          @failing_with = failing_with
        end

        def call
          return failure(@failing_with.to_sym, data: { available: 10 }) if @failing_with

          success(transferred: @amount)
        end
      end
    )
  end

  # Each example defines the one action it exercises.
  def action(&body)
    stub_const(
      'CallServiceSpecTransfersController',
      Class.new(ActionController::Base) do
        after_action { response.headers['X-After-Action'] = 'ran' }

        define_method(:run, &body)

        def transfer_params
          params.permit(:amount, :failing_with)
        end
      end
    )
  end

  def transfer(**params)
    post '/transfers/run', params: params, as: :json
  end

  def body_after_transfer(**params)
    transfer(**params)
    response.body
  end

  describe 'a success' do
    it 'runs the success handler with the data' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.success { |data| render json: data, status: :created }
        end
      end

      transfer(amount: 75)

      expect(response).to have_http_status(:created)
      expect(response.parsed_body).to eq('transferred' => 75)
    end

    it 'returns the data to an action that declares no success handler' do
      action do
        data = call_service Treasury::TransferGold, transfer_params
        render json: { doubled: data.transferred * 2 }
      end

      transfer(amount: 20)

      expect(response.parsed_body).to eq('doubled' => 40)
    end

    it 'keeps the whole response in @result' do
      action do
        call_service Treasury::TransferGold, transfer_params
        render json: { success: @result.success? }
      end

      transfer

      expect(response.parsed_body).to eq('success' => true)
    end
  end

  describe 'a failure with a handler' do
    it 'runs the handler with the error' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.failure(:'treasury.insufficient_funds') { |error| render json: error.to_h, status: :unprocessable_entity }
        end
      end

      transfer(failing_with: 'treasury.insufficient_funds')

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('code' => 'treasury.insufficient_funds', 'data' => { 'available' => 10 })
    end

    it 'matches a handler by full code, by group and by kind' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.failure(:'payments.card.expired') { render plain: 'code' }
          on.failure(:payments) { render plain: 'group' }
          on.failure(kind: :conflict) { render plain: 'kind' }
        end
      end

      expect(body_after_transfer(failing_with: 'payments.card.expired')).to eq('code')
      expect(body_after_transfer(failing_with: 'payments.card.declined')).to eq('group')
      expect(body_after_transfer(failing_with: 'account_frozen')).to eq('kind')
    end

    it 'uses the first handler that matches, and a handler with no name matches any failure' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.failure(kind: :not_found) { render plain: 'not found' }
          on.failure { render plain: 'anything else' }
        end
      end

      expect(body_after_transfer(failing_with: 'treasury.account_not_found')).to eq('not found')
      expect(body_after_transfer(failing_with: 'account_frozen')).to eq('anything else')
    end

    it 'ends the action once the handler has rendered, and still runs after_action callbacks' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.failure { head :conflict }
        end
        raise 'the action went on after the handler rendered'
      end

      transfer(failing_with: 'account_frozen')

      expect(response).to have_http_status(:conflict)
      expect(response.headers['X-After-Action']).to eq('ran')
    end

    it 'gives the action the value of a handler that does not render' do
      action do
        rates = call_service(Treasury::TransferGold, transfer_params) { |on| on.failure { [] } }
        render json: { rates: rates }
      end

      transfer(failing_with: 'account_frozen')

      expect(response.parsed_body).to eq('rates' => [])
    end
  end

  describe 'a failure without a handler' do
    it 'raises a Servus::Failure of the subclass for its kind' do
      action { call_service Treasury::TransferGold, transfer_params }

      expect { transfer(failing_with: 'treasury.account_not_found') }
        .to raise_error(Servus::Failure::NotFound, 'treasury.account_not_found: Account not found')
    end

    it 'raises when no handler matches' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.failure(kind: :not_found) { head :not_found }
        end
      end

      expect { transfer(failing_with: 'account_frozen') }.to raise_service_failure(:account_frozen)
    end

    it 'raises when the handler has no respond_to branch for the format' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.failure { respond_to { |format| format.html { head :conflict } } }
        end
      end

      expect { transfer(failing_with: 'account_frozen') }.to raise_service_failure(:account_frozen)
    end

    it 'is rendered by a rescue_from the application declares' do
      action { call_service Treasury::TransferGold, transfer_params }
      CallServiceSpecTransfersController.rescue_from(Servus::Failure) do |failure|
        render json: { error: failure.error.to_h }, status: failure.status
      end

      transfer(failing_with: 'treasury.account_not_found')

      expect(response).to have_http_status(:not_found)
      expect(response.parsed_body.dig('error', 'code')).to eq('treasury.account_not_found')
    end
  end

  describe 'a handler that names what the catalog does not have' do
    it 'raises when the handlers are declared, before any failure' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.failure(:insufficient_funds) { head :unprocessable_entity }
        end
      end

      expect { transfer(amount: 5) }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"treasury.insufficient_funds"/)
    end

    it 'raises for a kind that is not one' do
      action do
        call_service(Treasury::TransferGold, transfer_params) { |on| on.failure(kind: :teapot) { head :ok } }
      end

      expect { transfer(amount: 5) }.to raise_error(ArgumentError, /:teapot is not a kind/)
    end
  end

  describe 'the statuses Rails gives unhandled exceptions' do
    def status_for(exception_class)
      ActionDispatch::ExceptionWrapper.status_code_for_exception(exception_class.name)
    end

    it 'gives a failure the status of its kind' do
      expect(status_for(Servus::Failure::NotFound)).to eq(404)
      expect(status_for(Servus::Failure::Conflict)).to eq(409)
    end

    it 'gives a failure of a kind the catalog adds its status' do
      expect(status_for(Servus::Failure::LegalHold)).to eq(451)
    end

    it 'answers 422 to arguments that break a schema' do
      expect(status_for(Servus::InvalidArgumentsError)).to eq(422)
    end
  end
end
