# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'call_service', type: :request do
  before(:all) do
    Rails.application.routes.draw do
      post 'transfers/:action_name', to: 'call_service_spec_transfers#run'
    end
  end

  after(:all) { Rails.application.reload_routes! }

  # A service that declines with the code it is given, or completes.
  before do
    stub_const(
      'Treasury::TransferGold',
      Class.new(Servus::Base) do
        schema arguments: {
          type: 'object',
          properties: {
            amount: { type: 'integer', default: 50 },
            declining_with: { type: 'string' }
          }
        }

        def call
          return decline(declining_with.to_sym, data: { available: 10 }) if declining_with

          complete(transferred: amount)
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
          params.permit(:amount, :declining_with)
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

  describe 'a completion' do
    context 'with a complete handler' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.complete { |data| render json: data, status: :created }
          end
        end

        transfer(amount: 75)
      end

      it 'answers with the status the complete handler renders' do
        expect(response).to have_http_status(:created)
      end

      it 'passes the data to the complete handler' do
        expect(response.parsed_body).to eq('transferred' => 75)
      end
    end

    it 'returns the data to an action that declares no complete handler' do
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
        render json: { completed: @result.completed? }
      end

      transfer

      expect(response.parsed_body).to eq('completed' => true)
    end
  end

  describe 'a decline with a handler' do
    context 'when the handler renders the reason' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.decline(:'treasury.insufficient_funds') do |reason|
              render json: reason.to_h, status: :unprocessable_entity
            end
          end
        end

        transfer(declining_with: 'treasury.insufficient_funds')
      end

      it 'answers with the status the handler renders' do
        expect(response).to have_http_status(:unprocessable_entity)
      end

      it 'passes the reason to the handler' do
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
            on.decline(:'payments.card.expired') { render plain: 'code' }
            on.decline(:payments) { render plain: 'group' }
            on.decline(kind: :conflict) { render plain: 'kind' }
          end
        end
      end

      it 'matches a handler by full code' do
        expect(body_after_transfer(declining_with: 'payments.card.expired')).to eq('code')
      end

      it 'matches a handler by group' do
        expect(body_after_transfer(declining_with: 'payments.card.refused')).to eq('group')
      end

      it 'matches a handler by kind' do
        expect(body_after_transfer(declining_with: 'account_frozen')).to eq('kind')
      end
    end

    context 'with a kind handler followed by a handler with no name' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.decline(kind: :not_found) { render plain: 'not found' }
            on.decline { render plain: 'anything else' }
          end
        end
      end

      it 'uses the first handler that matches' do
        expect(body_after_transfer(declining_with: 'treasury.account_not_found')).to eq('not found')
      end

      it 'lets the handler with no name match any other decline' do
        expect(body_after_transfer(declining_with: 'account_frozen')).to eq('anything else')
      end
    end

    context 'when the handler renders and the action would go on' do
      before do
        action do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.decline { head :conflict }
          end
          raise 'the action went on after the handler rendered'
        end

        transfer(declining_with: 'account_frozen')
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
        rates = call_service(Treasury::TransferGold, transfer_params) { |on| on.decline { [] } }
        render json: { rates: rates }
      end

      transfer(declining_with: 'account_frozen')

      expect(response.parsed_body).to eq('rates' => [])
    end
  end

  describe 'a decline without a handler' do
    it 'raises a Servus::Error of the subclass for its kind' do
      action { call_service Treasury::TransferGold, transfer_params }

      expect { transfer(declining_with: 'treasury.account_not_found') }
        .to raise_error(Servus::Error::NotFound, 'treasury.account_not_found: Account not found')
    end

    it 'raises when no handler matches' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.decline(kind: :not_found) { head :not_found }
        end
      end

      expect { transfer(declining_with: 'account_frozen') }.to raise_service_error(:account_frozen)
    end

    it 'raises when the handler has no respond_to branch for the format' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.decline { respond_to { |format| format.html { head :conflict } } }
        end
      end

      expect { transfer(declining_with: 'account_frozen') }.to raise_service_error(:account_frozen)
    end

    context 'when the application declares a rescue_from' do
      before do
        action { call_service Treasury::TransferGold, transfer_params }
        CallServiceSpecTransfersController.rescue_from(Servus::Error) do |error|
          render json: { reason: error.reason.to_h }, status: error.status
        end

        transfer(declining_with: 'treasury.account_not_found')
      end

      it 'is rendered with the status of its kind' do
        expect(response).to have_http_status(:not_found)
      end

      it 'gives the rescue_from the error' do
        expect(response.parsed_body.dig('reason', 'code')).to eq('treasury.account_not_found')
      end
    end
  end

  describe 'a handler that names what the catalog does not have' do
    it 'raises when the handlers are declared, before any decline' do
      action do
        call_service Treasury::TransferGold, transfer_params do |on|
          on.decline(:insufficient_funds) { head :unprocessable_entity }
        end
      end

      expect { transfer(amount: 5) }
        .to raise_error(Servus::Codes::UnknownCodeError, /Did you mean :"treasury.insufficient_funds"/)
    end

    it 'raises for a kind that is not one' do
      action do
        call_service(Treasury::TransferGold, transfer_params) { |on| on.decline(kind: :teapot) { head :ok } }
      end

      expect { transfer(amount: 5) }.to raise_error(ArgumentError, /:teapot is not a kind/)
    end
  end

  describe 'in a before_action' do
    def callback(&body)
      stub_const(
        'CallServiceSpecTransfersController',
        Class.new(ActionController::Base) do
          before_action :check
          after_action { response.headers['X-After-Action'] = 'ran' }

          define_method(:check, &body)

          def run
            render json: { ran: true }
          end

          def transfer_params
            params.permit(:amount, :declining_with)
          end
        end
      )
    end

    context 'when a handler renders' do
      before do
        callback do
          call_service Treasury::TransferGold, transfer_params do |on|
            on.decline { |reason| render json: { reason: reason.code }, status: :forbidden }
          end
        end

        transfer(declining_with: 'treasury.insufficient_funds')
      end

      it 'answers with what the handler rendered' do
        expect(response).to have_http_status(:forbidden)
      end

      it 'does not run the action' do
        expect(response.parsed_body).to eq('reason' => 'treasury.insufficient_funds')
      end
    end

    context 'when the service completes' do
      before do
        callback { @transferred = call_service(Treasury::TransferGold, transfer_params).transferred }

        transfer(amount: 5)
      end

      it 'goes on to the action' do
        expect(response.parsed_body).to eq('ran' => true)
      end

      it 'still runs the after_action callbacks' do
        expect(response.headers['X-After-Action']).to eq('ran')
      end
    end

    context 'when a decline has no handler' do
      before { callback { call_service Treasury::TransferGold, transfer_params } }

      it 'raises the decline' do
        expect { transfer(declining_with: 'treasury.insufficient_funds') }.to raise_error(Servus::Error)
      end
    end
  end

  describe 'the statuses Rails gives unhandled exceptions' do
    def status_for(exception_class)
      ActionDispatch::ExceptionWrapper.status_code_for_exception(exception_class.name)
    end

    it 'gives a not_found error 404' do
      expect(status_for(Servus::Error::NotFound)).to eq(404)
    end

    it 'gives a conflict error 409' do
      expect(status_for(Servus::Error::Conflict)).to eq(409)
    end

    it 'gives an error of a kind the catalog adds its status' do
      expect(status_for(Servus::Error::LegalHold)).to eq(451)
    end

    it 'answers 422 to arguments that break a schema' do
      expect(status_for(Servus::InvalidArgumentsError)).to eq(422)
    end
  end
end
