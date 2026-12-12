# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'config.default_context', type: :request do
  before(:all) do
    Rails.application.routes.draw do
      get 'default_context/run', to: 'default_context_spec#run'
    end
  end

  after(:all) { Rails.application.reload_routes! }

  # Sets the acting user in a before_action, as an app sets Current, and
  # renders the context a service runs in.
  before do
    stub_const(
      'DefaultContextSpecController',
      Class.new(ActionController::Base) do
        attr_reader :acting_user

        before_action { @acting_user = params[:user] }

        def run
          render json: Servus.context.to_h
        end
      end
    )
  end

  around do |example|
    original = Servus.config.default_context
    example.run
  ensure
    Servus.config.default_context = original
  end

  def context_after(**params)
    get '/default_context/run', params: params, headers: { 'X-Request-Id' => 'req-42' }
    JSON.parse(response.body, symbolize_names: true)
  end

  it 'runs the action with no context when none is configured' do
    Servus.config.default_context = nil

    expect(context_after(user: 'alice')).to include(actor: nil, correlation_id: nil, attributes: {})
  end

  it "runs the action in the context the lambda returns, using the controller's methods after before_action" do
    Servus.config.default_context = -> { { actor: "user:#{acting_user}", tenant_id: 'acme' } }

    expect(context_after(user: 'alice')).to include(actor: 'user:alice', attributes: { tenant_id: 'acme' })
  end

  it 'uses the request id as the correlation id' do
    Servus.config.default_context = -> { {} }

    expect(context_after[:correlation_id]).to eq('req-42')
  end

  it 'keeps a correlation id the lambda names' do
    Servus.config.default_context = -> { { correlation_id: 'trace-7' } }

    expect(context_after[:correlation_id]).to eq('trace-7')
  end

  it 'leaves the context once the action ends' do
    Servus.config.default_context = -> { { actor: 'someone' } }

    context_after

    expect(Servus.context.actor).to be_nil
  end
end
