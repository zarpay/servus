# frozen_string_literal: true

# Run on its own, with gemfiles/core.gemfile: `bundle exec rake spec:standalone`.
# It is not part of the main suite, which loads Rails components.

require 'servus'

Servus.config.logger = Logger.new(nil)

class PositiveAmountGuard < Servus::Guard
  message 'Amount must be positive'

  def test = amount.positive?
end

class StandaloneTransfer < Servus::Base
  schema arguments: { type: 'object', required: ['amount'], properties: { amount: { type: 'integer' } } },
         result: { type: 'object', required: ['transferred'] }

  rescue_from ZeroDivisionError, use: Servus::Support::Errors::ServiceUnavailableError

  def initialize(amount:, mode: :transfer)
    @amount = amount
    @mode = mode
  end

  def call
    enforce_positive_amount!(amount: @amount)
    return failure('Refused', data: { reason: 'closed' }) if @mode == :refuse

    1 / 0 if @mode == :crash
    success(transferred: @amount)
  end
end

RSpec.describe 'Servus without Rails' do
  it 'loads no Rails component beyond ActiveSupport' do
    expect([defined?(Rails), defined?(ActionController), defined?(ActiveJob), defined?(ActiveRecord)]).to all(be_nil)
  end

  it 'returns a success' do
    expect(StandaloneTransfer.call(amount: 5).data.transferred).to eq(5)
  end

  it 'returns a failure with data' do
    response = StandaloneTransfer.call(amount: 5, mode: :refuse)

    expect(response).to be_failure
    expect(response.data.reason).to eq('closed')
  end

  it 'validates arguments against the schema' do
    expect { StandaloneTransfer.call(amount: 'five') }
      .to raise_error(Servus::Support::Errors::InvalidArgumentsError, /is not an integer/)
  end

  it 'fails through a guard' do
    response = StandaloneTransfer.call(amount: -1)

    expect(response.error).to be_a(Servus::Support::Errors::GuardError)
    expect(response.error.message).to eq('Amount must be positive')
  end

  it 'turns a declared exception into a failure' do
    expect(StandaloneTransfer.call(amount: 5, mode: :crash).error)
      .to be_a(Servus::Support::Errors::ServiceUnavailableError)
  end
end
