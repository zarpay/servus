# frozen_string_literal: true

RSpec.describe Servus::Errors::Catalog do
  subject(:catalog) { Servus::Errors.catalog }

  def load(*documents, &block)
    with_error_catalog(*documents, &block || proc { |loaded| loaded })
  end

  describe 'reading entries' do
    it 'reads flat and nested entries, naming each by its dotted path' do
      expect(catalog.codes).to include(:account_frozen, :'treasury.insufficient_funds', :'payments.card.declined')
    end

    it 'reads an entry with its kind, description, message and data schema' do
      entry = catalog[:'treasury.insufficient_funds']

      expect(entry.kind).to eq(:unprocessable)
      expect(entry.description).to eq('The source account cannot cover the transfer amount.')
      expect(entry.message).to include('en' => 'Only %{available} gold dragons available')
      expect(entry.data_schema['required']).to eq(['available'])
    end

    it 'always includes the errors Servus ships' do
      expect(load("errors: {}\n").codes).to include(:'servus.guards.presence')
    end

    it 'knows which names are groups' do
      expect(catalog.group?(:'payments.card')).to be(true)
      expect(catalog.group?(:payments)).to be(true)
      expect(catalog.group?(:'payments.card.declined')).to be(false)
    end
  end

  describe 'kinds' do
    it 'adds the kinds a file declares to the defaults' do
      expect(catalog.kinds.status(:payment_required)).to eq(402)
      expect(catalog.kinds.status(:not_found)).to eq(404)
    end

    it 'lets a file change a default status' do
      expect(load("kinds:\n  unprocessable: 400\n").kinds.status(:unprocessable)).to eq(400)
    end
  end

  describe '#resolve' do
    it 'looks a short code up from the namespace outwards' do
      expect(catalog.resolve(:insufficient_funds, namespace: 'treasury.transfers.create').code)
        .to eq(:'treasury.insufficient_funds')
    end

    it 'prefers the entry nearest the namespace' do
      found = load(<<~YAML) { |loaded| loaded.resolve(:locked, namespace: 'treasury.vault') }
        errors:
          locked: { kind: conflict, message: Locked }
          treasury:
            locked: { kind: conflict, message: Treasury locked }
            vault:
              locked: { kind: conflict, message: Vault locked }
      YAML

      expect(found.code).to eq(:'treasury.vault.locked')
    end

    it 'finds a top-level code from any namespace' do
      expect(catalog.resolve(:account_frozen, namespace: 'treasury.transfers').code).to eq(:account_frozen)
    end

    it 'takes a dotted name as a full code, whatever the namespace' do
      expect(catalog.resolve(:'card.declined', namespace: 'payments')).to be_nil
      expect(catalog.resolve(:'payments.card.declined', namespace: 'treasury').code).to eq(:'payments.card.declined')
    end

    it 'returns nil for a code that is nowhere' do
      expect(catalog.resolve(:nope, namespace: 'treasury')).to be_nil
    end
  end

  describe 'what it refuses' do
    def refuse(*documents, message)
      expect { load(*documents) }.to raise_error(Servus::Errors::InvalidCatalogError, message)
    end

    it 'refuses a code declared in two files, naming both' do
      document = "errors:\n  twice: { kind: conflict, message: Twice }\n"

      refuse(document, document, /twice is declared in both .+ and .+/)
    end

    it 'refuses an entry with an unknown kind' do
      refuse("errors:\n  odd: { kind: teapot, message: Odd }\n", /odd has unknown kind teapot. Known: invalid/)
    end

    it 'refuses one kind given two statuses' do
      refuse("kinds:\n  gone: 410\n", "kinds:\n  gone: 404\n", /kind gone is given status 410 in .+ and 404 in/)
    end

    it 'accepts one kind given the same status twice' do
      expect(load("kinds:\n  gone: 410\n", "kinds:\n  gone: 410\n").kinds.status(:gone)).to eq(410)
    end

    it 'refuses an entry that holds another entry' do
      refuse(<<~YAML, /parent has unknown keys child. An entry is a leaf/)
        errors:
          parent:
            kind: conflict
            child: { kind: conflict }
      YAML
    end

    it 'refuses a group named after an entry key, which is usually an entry missing its kind' do
      refuse("errors:\n  forgot:\n    message:\n      en: Hello\n", /forgot.message is not a valid group name/)
    end

    it 'refuses a value that is neither an entry nor a group' do
      refuse("errors:\n  loose: just text\n", /loose must be an entry or a group/)
    end

    it 'refuses codes under the reserved servus group' do
      refuse("errors:\n  servus:\n    mine: { kind: conflict }\n", /`servus` group is reserved/)
    end

    it 'refuses unknown top-level keys' do
      refuse("codes: {}\n", /top level may hold only `kinds` and `errors`/)
    end

    it 'refuses YAML that does not parse' do
      refuse("errors: [unclosed\n", /errors.*yml/)
    end
  end

  describe 'what it warns about' do
    it 'warns about an entry with no message for the default locale' do
      warnings = load(<<~YAML).warnings
        errors:
          silent: { kind: conflict }
          spanish_only: { kind: conflict, message: { es: Hola } }
          fine: { kind: conflict, message: Fine }
      YAML

      expect(warnings).to contain_exactly(
        'silent has no message for the default locale',
        'spanish_only has no message for the default locale'
      )
    end

    it 'does not warn when I18n holds the message' do
      I18n.backend.store_translations(:en, servus: { errors: { silent: 'Shh' } })

      expect(load("errors:\n  silent: { kind: conflict }\n").warnings).to be_empty
    ensure
      I18n.backend.reload!
    end

    it 'warns about a group named like a kind' do
      warnings = load("errors:\n  conflict:\n    stale: { kind: conflict, message: Stale }\n").warnings

      expect(warnings).to eq(['group conflict has the same name as a kind; handlers match the group first'])
    end
  end
end
