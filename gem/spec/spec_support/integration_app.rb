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

    # The user and the order are each a record or its id.
    schema(
      arguments: {
        type: 'object',
        required: %w[user order],
        properties: {
          user: {},
          order: {}
        }
      },
      result: {
        type: 'object',
        required: %w[charged_amount],
        properties: {
          charged_amount: { type: 'number' }
        }
      },
      decline: {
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

    def call
      if user.balance < order.total
        decline(
          :'records.invalid',
          message: 'Insufficient funds',
          data: { reason: 'insufficient_balance', balance: user.balance.to_f }
        )
      end

      complete(charged_amount: order.total.to_f, user_name: user.name)
    end
  end

  class NotifyUsers < Servus::Base
    lazily :sender, finds: User, by: :email
    lazily :recipients, finds: User

    # The sender is a user or its email, the recipients users or their ids.
    schema arguments: {
      type: 'object',
      required: %w[sender recipients message],
      properties: {
        sender: {},
        recipients: { type: 'array' },
        message: { type: 'string' }
      }
    }

    def call
      complete(
        from: sender.email,
        to_count: recipients.length,
        message: message
      )
    end
  end
end
