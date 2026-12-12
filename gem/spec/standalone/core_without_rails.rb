# frozen_string_literal: true

# Run on its own, with gemfiles/core.gemfile: `bundle exec rake spec:standalone`.
# It is not part of the main suite, which loads Rails components.

require 'servus'

Servus.config.logger     = Logger.new(nil)
Servus.config.codes_path = File.expand_path('codes.yml', __dir__)

class PositiveAmountGuard < Servus::Guard
  schema arguments: {
    type: 'object',
    required: %w[amount],
    properties: {
      amount: { type: 'integer' }
    }
  }

  def verify
    decline(:'transfers.amount_not_positive') unless amount.positive?
  end
end

class StandaloneTransfer < Servus::Base
  schema arguments: {
           type: 'object',
           required: %w[amount],
           properties: {
             amount: { type: 'integer' },
             mode: { type: 'string', default: 'transfer' }
           }
         },
         result: { type: 'object', required: ['transferred'] }

  rescue_from ZeroDivisionError, use: :'ledger.unavailable'

  def call
    PositiveAmountGuard.enforce!(amount: amount)
    decline(:'transfers.refused', data: { reason: 'closed' }) if mode == 'refuse'

    1 / 0 if mode == 'crash'
    complete(transferred: amount)
  end
end

class StandaloneTransferred < Servus::Event
  event_name :standalone_transferred

  schema payload: { type: 'object', required: ['transferred'] }
end

class StandaloneEmittingTransfer < Servus::Base
  emits :standalone_transferred, on: :complete, with: ->(result) { { transferred: result.data.transferred, amount: 5 } }

  def call
    complete(transferred: 5)
  end
end

RSpec.describe 'Servus without Rails' do
  it 'loads no Rails component beyond ActiveSupport' do
    expect([defined?(Rails), defined?(ActionController), defined?(ActiveJob), defined?(ActiveRecord)]).to all(be_nil)
  end

  it 'returns a completion' do
    expect(StandaloneTransfer.call(amount: 5).data.transferred).to eq(5)
  end

  it 'returns a decline with data' do
    response = StandaloneTransfer.call(amount: 5, mode: 'refuse')

    expect(response).to be_declined
    expect(response.data).to be_nil
    expect(response.reason.to_h)
      .to eq(code: :'transfers.refused', kind: :conflict, message: 'Refused', data: { reason: 'closed' })
  end

  it 'validates arguments against the schema' do
    expect { StandaloneTransfer.call(amount: 'five') }
      .to raise_error(Servus::InvalidArgumentsError, /is not an integer/)
  end

  it 'declines through a guard' do
    response = StandaloneTransfer.call(amount: -1)

    expect(response.reason.code).to eq(:'transfers.amount_not_positive')
    expect(response.reason.kind).to eq(:unprocessable)
    expect(response.reason.message).to eq('Amount must be positive')
  end

  it 'turns a declared exception into a decline' do
    reason = StandaloneTransfer.call(amount: 5, mode: 'crash').reason

    expect(reason.kind).to eq(:unavailable)
    expect(reason.cause).to be_a(ZeroDivisionError)
  end

  it 'emits an event with its metadata, dispatching at once with no ActiveRecord loaded' do
    received     = []
    subscription = Servus::Events::Bus.subscribe_all { |*args| received << args }

    Servus.with_context(actor: 'User#1', tenant: 'acme') { StandaloneEmittingTransfer.call }

    expect(received.size).to eq(1)
    name, payload, metadata = received.first
    expect(name).to eq(:standalone_transferred)
    expect(payload).to eq({ transferred: 5, amount: 5 })
    expect(metadata).to have_attributes(
      name: :standalone_transferred,
      actor: 'User#1',
      attributes: { tenant: 'acme' },
      service: 'StandaloneEmittingTransfer',
      correlation_id: a_kind_of(String),
      causation_id: a_kind_of(String)
    )
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  it 'defines the extension error classes, so rescue_from can name them' do
    expect(Servus::Extensions::Lazily::Errors::NotFoundError).to be < StandardError
    expect(Servus::Extensions::Async::Errors::JobEnqueueError).to be < StandardError
  end
end
