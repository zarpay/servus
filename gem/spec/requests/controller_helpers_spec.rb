# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Controller helpers', type: :request do
  before(:all) do
    Rails.application.routes.draw do
      post 'transfers', to: 'request_spec_transfers#create'
    end
  end

  after(:all) { Rails.application.reload_routes! }

  before do
    stub_const('RequestSpecTransfer', Class.new(Servus::Base) do
      def initialize(amount:)
        @amount = amount.to_i
      end

      def call
        return failure(:'treasury.account_not_found', data: { account_id: 7 }) if @amount.zero?

        success(transferred: @amount)
      end
    end)

    stub_const('RequestSpecTransfersController', Class.new(ActionController::API) do
      def create
        run_service RequestSpecTransfer, { amount: params[:amount] }
        render json: @result.data, status: :created unless performed?
      end
    end)
  end

  it 'includes the helpers in every controller through the Railtie' do
    expect(ActionController::API.ancestors).to include(Servus::Helpers::ControllerHelpers)
  end

  it 'leaves a success for the action to render' do
    post '/transfers', params: { amount: 50 }

    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to eq('transferred' => 50)
  end

  it 'renders a failure as JSON, with the status its error kind carries' do
    post '/transfers', params: { amount: 0 }

    expect(response).to have_http_status(:not_found)
    expect(response.parsed_body).to eq(
      'error' => {
        'code' => 'treasury.account_not_found',
        'kind' => 'not_found',
        'message' => 'Account not found',
        'data' => { 'account_id' => 7 }
      }
    )
  end
end
