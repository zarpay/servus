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
      expect(entry.message).to eq('Only %{available} gold dragons available')
      expect(entry.data_schema['required']).to eq(['available'])
    end

    it 'always includes the errors Servus ships' do
      expect(load("errors: {}\n").codes).to include(:'servus.guards.presence')
    end
  end

  describe 'kinds' do
    it 'adds the kinds a file declares to the defaults' do
      expect(catalog.kinds.status(:legal_hold)).to eq(451)
      expect(catalog.kinds.status(:not_found)).to eq(404)
    end

    it 'lets a file change a default status' do
      expect(load("kinds:\n  unprocessable: 400\n").kinds.status(:unprocessable)).to eq(400)
    end
  end

  describe '#group?' do
    it 'is true for a path that codes sit under, and false for a code or a partial segment' do
      expect(catalog.group?(:payments)).to be(true)
      expect(catalog.group?(:'payments.card')).to be(true)
      expect(catalog.group?(:'payments.card.declined')).to be(false)
      expect(catalog.group?(:'payments.ca')).to be(false)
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
      refuse("errors:\n  odd: { kind: teapot, message: Odd }\n", /odd has unknown kind teapot. Known: bad_request/)
    end

    it 'refuses a message given per locale, pointing at the locale files' do
      refuse("errors:\n  odd: { kind: conflict, message: { en: Odd, es: Raro } }\n",
             /odd has a message that is not a String.*servus.errors.odd/)
    end

    it 'lets a later file change the status of a kind' do
      expect(load("kinds:\n  gone: 410\n", "kinds:\n  gone: 404\n").kinds.status(:gone)).to eq(404)
    end
  end
end
