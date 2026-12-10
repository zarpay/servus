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
        schema arguments: {
          type: 'object',
          properties: {
            amount: { type: 'integer', default: 50 },
            failing_with: { type: 'string' }
          }
        }

        def call
          return failure(failing_with.to_sym, data: { available: 10 }) if failing_with

          success(transferred: amount)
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
    context 'with a success handler' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.success { |data| render json: data, status: :created }
          end
        end

        transfer(amount: 75)
      end

      it 'answers with the status the success handler renders' do
        expect(response).to have_http_status(:created)
      end

      it 'passes the data to the success handler' do
        expect(response.parsed_body).to eq('transferred' => 75)
      end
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
    context 'when the handler renders the error' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.failure(:'treasury.insufficient_funds') do |error|
              render json: error.to_h, status: :unprocessable_entity
            end
          end
        end

        transfer(failing_with: 'treasury.insufficient_funds')
      end

      it 'answers with the status the handler renders' do
        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'passes the error to the handler' do
        expect(response.parsed_body).to include(
          'code' => 'treasury.insufficient_funds',
          'data' => { 'available' => 10 }
        )
      end
    end

    context 'with handlers for a full code, a group and a kind' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.failure(:'payments.card.expired') { render plain: 'code' }
            on.failure(:payments) { render plain: 'group' }
            on.failure(kind: :conflict) { render plain: 'kind' }
          end
        end
      end

      it 'matches a handler by full code' do
        expect(body_after_transfer(failing_with: 'payments.card.expired')).to eq('code')
      end

      it 'matches a handler by group' do
        expect(body_after_transfer(failing_with: 'payments.card.declined')).to eq('group')
      end

      it 'matches a handler by kind' do
        expect(body_after_transfer(failing_with: 'account_frozen')).to eq('kind')
      end
    end

    context 'with a kind handler followed by a handler with no name' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.failure(kind: :not_found) { render plain: 'not found' }
            on.failure { render plain: 'anything else' }
          end
        end
      end

      it 'uses the first handler that matches' do
        expect(body_after_transfer(failing_with: 'treasury.account_not_found')).to eq('not found')
      end

      it 'lets the handler with no name match any other failure' do
        expect(body_after_transfer(failing_with: 'account_frozen')).to eq('anything else')
      end
    end

    context 'when the handler renders and the action would go on' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.failure { head :conflict }
          end
          raise 'the action went on after the handler rendered'
        end

        transfer(failing_with: 'account_frozen')
      end

      it 'ends the action once the handler has rendered' do
        expect(response).to have_http_status(:conflict)
      end

      it 'still runs after_action callbacks' do
        expect(response.headers['X-After-Action']).to eq('ran')
      end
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

    context 'when the application declares a rescue_from' do
      before do
        action { call_service Treasury::TransferGold, transfer_params }
        CallServiceSpecTransfersController.rescue_from(Servus::Failure) do |failure|
          render json: { error: failure.error.to_h }, status: failure.status
        end

        transfer(failing_with: 'treasury.account_not_found')
      end

      it 'is rendered with the status of its kind' do
        expect(response).to have_http_status(:not_found)
      end

      it 'gives the rescue_from the error' do
        expect(response.parsed_body.dig('error', 'code')).to eq('treasury.account_not_found')
      end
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

    it 'gives a not_found failure 404' do
      expect(status_for(Servus::Failure::NotFound)).to eq(404)
    end

    it 'gives a conflict failure 409' do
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
