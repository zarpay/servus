# frozen_string_literal: true

require 'spec_helper'
require 'spec_support/memory_database'

MemoryDatabase.connect!
ActiveRecord::Migration.suppress_messages do
  ActiveRecord::Schema.define do
    create_table :rendering_vaults, force: true do |t|
      t.string :secret
    end
  end
end

class RenderingVault < ActiveRecord::Base; end

RSpec.describe Servus::Support::Rendering do
  describe '.render' do
    it 'leaves plain values as they are' do
      expect(described_class.render({ name: 'Ada', count: 1, ok: true, none: nil, kind: :admin }))
        .to eq({ name: 'Ada', count: 1, ok: true, none: nil, kind: :admin })
    end

    it 'shows a saved record as its class and id, never its columns' do
      vault = RenderingVault.create!(secret: 'gringotts')

      expect(described_class.render(vault)).to eq("RenderingVault##{vault.id}")
    end

    it 'shows an unsaved record as new' do
      expect(described_class.render(RenderingVault.new(secret: 'x'))).to eq('RenderingVault#new')
    end

    it 'shows a relation without loading it' do
      relation = RenderingVault.where(secret: 'x')

      expect(described_class.render(relation)).to eq('RenderingVault(relation)')
      expect(relation).not_to be_loaded
    end

    it 'renders inside hashes and arrays, recursively' do
      vault = RenderingVault.create!(secret: 's')

      expect(described_class.render({ vaults: [vault, { inner: vault }], scope: RenderingVault.all }))
        .to eq({ vaults: ["RenderingVault##{vault.id}", { inner: "RenderingVault##{vault.id}" }],
                 scope: 'RenderingVault(relation)' })
    end

    it 'turns a DataObject into a Hash' do
      data = Servus::Support::DataObject.new({ user: { id: 1 } })

      expect(described_class.render(data)).to eq({ user: { id: 1 } })
    end

    it 'turns a Data into a Hash, rendering its members' do
      transfer = Data.define(:vault, :amount)
      vault = RenderingVault.create!(secret: 's')

      expect(described_class.render(transfer.new(vault:, amount: 5)))
        .to eq({ vault: "RenderingVault##{vault.id}", amount: 5 })
    end

    it 'turns a Struct into a Hash' do
      point = Struct.new(:x, :y)

      expect(described_class.render([point.new(1, 2)])).to eq([{ x: 1, y: 2 }])
    end
  end

  describe 'in log parameters' do
    after { Servus.config.log_filter_parameters = [] }

    it 'renders records before filtering, so a filtered key hides the rendered value' do
      vault = RenderingVault.create!(secret: 's')
      Servus.config.log_filter_parameters = %i[secret]

      expect(Servus::Support::Logger.log_parameters({ vault:, secret: 'x' }))
        .to eq({ vault: "RenderingVault##{vault.id}", secret: '[FILTERED]' })
    end
  end
end
