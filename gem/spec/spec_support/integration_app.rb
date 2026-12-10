# frozen_string_literal: true

require 'spec_support/memory_database'
require 'servus/extensions/lazily'

# ── Database Setup ───────────────────────────────────────────────────────────

MemoryDatabase.connect!

ActiveRecord::Schema.define do
  create_table :users, force: true do |t|
    t.string :email, null: false
    t.string :name, null: false
    t.decimal :balance, precision: 10, scale: 2, default: 0
    t.timestamps null: false
  end

  create_table :orders, force: true do |t|
    t.integer :user_id, null: false
    t.decimal :total, precision: 10, scale: 2, null: false
    t.string :status, default: 'pending'
    t.timestamps null: false
  end
end

# ── Models ───────────────────────────────────────────────────────────────────

class User < ActiveRecord::Base
  has_many :orders
end

class Order < ActiveRecord::Base
  belongs_to :user
end

# ── Load Extension ───────────────────────────────────────────────────────────

Servus::Extensions::Lazily.install! unless Servus::Base.respond_to?(:lazily)

# ── Services ─────────────────────────────────────────────────────────────────

module Integration
  class ProcessPayment < Servus::Base
    lazily :user, finds: User
    lazily :order, finds: Order

    schema(
      result: {
        type: 'object',
        required: %w[charged_amount],
        properties: {
          charged_amount: { type: 'number' }
        }
      },
      failure: {
        type: 'object',
        properties: {
          data: {
            type: 'object',
            required: %w[reason],
            properties: {
              reason: { type: 'string' },
              balance: { type: 'number' }
            }
          }
        }
      }
    )

    def initialize(user:, order:)
      @user  = user
      @order = order
    end

    def call
      if user.balance < order.total
        failure(
          :'records.invalid',
          message: 'Insufficient funds',
          data: { reason: 'insufficient_balance', balance: user.balance.to_f }
        )
      end

      success(charged_amount: order.total.to_f, user_name: user.name)
    end
  end

  class NotifyUsers < Servus::Base
    lazily :sender, finds: User, by: :email
    lazily :recipients, finds: User

    def initialize(sender:, recipients:, message:)
      @sender     = sender
      @recipients = recipients
      @message    = message
    end

    def call
      success(
        from: sender.email,
        to_count: recipients.length,
        message: @message
      )
    end
  end
end
