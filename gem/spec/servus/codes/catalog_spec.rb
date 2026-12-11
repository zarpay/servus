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
      expect(catalog[:'treasury.insufficient_funds']).to have_attributes(
        kind: :unprocessable,
        description: 'The source account cannot cover the transfer amount.',
        message: 'Only %{available} gold dragons available',
        data_schema: include('required' => ['available'])
      )
    end

    it 'holds only the codes its files declare' do
      expect(load("errors: {}\n").codes).to be_empty
    end
  end

  describe 'kinds' do
    it 'adds the kinds a file declares' do
      expect(catalog.kinds.status(:legal_hold)).to eq(451)
    end

    it 'keeps the default kinds alongside the declared ones' do
      expect(catalog.kinds.status(:not_found)).to eq(404)
    end

    it 'lets a file change a default status' do
      expect(load("kinds:\n  unprocessable: 400\n").kinds.status(:unprocessable)).to eq(400)
    end
  end

  describe '#group?' do
    it 'is true for a top-level path that codes sit under' do
      expect(catalog.group?(:payments)).to be(true)
    end

    it 'is true for a nested path that codes sit under' do
      expect(catalog.group?(:'payments.card')).to be(true)
    end

    it 'is false for a code' do
      expect(catalog.group?(:'payments.card.declined')).to be(false)
    end

    it 'is false for a partial segment' do
      expect(catalog.group?(:'payments.ca')).to be(false)
    end
  end

  describe 'what it refuses' do
    it 'refuses a code declared in two files, naming both' do
      document = "errors:\n  twice: { kind: conflict, message: Twice }\n"

      expect { load(document, document) }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /twice is declared in both .+ and .+/
      )
    end

    it 'refuses an entry with an unknown kind' do
      expect { load("errors:\n  odd: { kind: teapot, message: Odd }\n") }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /odd has unknown kind teapot. Known: bad_request/
      )
    end

    it 'refuses a message given per locale, pointing at the locale files' do
      expect { load("errors:\n  odd: { kind: conflict, message: { en: Odd, es: Raro } }\n") }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /odd has a message that is not a String.*servus.errors.odd/
      )
    end

    it 'refuses an entry with no kind, naming the file and the code' do
      expect { load("errors:\n  ledger:\n    odd: { message: Odd }\n") }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /\.yml: ledger\.odd has no kind:\. An entry takes kind:/
      )
    end

    it 'refuses an entry whose kind is misspelled' do
      expect { load("errors:\n  odd: { knd: conflict, message: Odd }\n") }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /odd has no kind:/
      )
    end

    it 'refuses an empty entry' do
      expect { load("errors:\n  odd:\n") }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /\.yml: odd is empty/
      )
    end

    it 'refuses a key an entry does not take, naming the file and the code' do
      expect { load("errors:\n  odd: { kind: conflict, status: 409 }\n") }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /\.yml: odd has status:, which an entry does not take\. An entry takes kind:, message:/
      )
    end

    it 'refuses a kind that is not a name' do
      expect { load("errors:\n  odd: { kind: , message: Odd }\n") }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /odd has kind: nil/
      )
    end

    it 'refuses errors: that is not a mapping' do
      expect { load("errors:\n  - odd\n") }.to raise_error(
        Servus::Errors::InvalidCatalogError,
        /errors: must hold groups and entries/
      )
    end

    it 'lets a later file change the status of a kind' do
      expect(load("kinds:\n  gone: 410\n", "kinds:\n  gone: 404\n").kinds.status(:gone)).to eq(404)
    end
  end
end
