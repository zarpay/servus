# frozen_string_literal: true

RSpec.describe Servus::Error do
  def build(...) = Servus::Errors.build(...)

  describe 'from a catalog code' do
    subject(:error) { build(:'treasury.insufficient_funds', data: { available: 10 }) }

    it 'takes its code and kind from the entry' do
      expect(error.code).to eq(:'treasury.insufficient_funds')
      expect(error.kind).to eq(:unprocessable)
      expect(error.entry.description).to eq('The source account cannot cover the transfer amount.')
    end

    it 'wraps its data for accessor access' do
      expect(error.data.available).to eq(10)
    end

    it 'is not from a guard, and has no cause, unless told so' do
      expect(error).not_to be_guard
      expect(error.cause).to be_nil
    end
  end

  describe '#message' do
    around do |example|
      locales = I18n.available_locales
      I18n.available_locales = %i[en es fr]
      example.run
    ensure
      I18n.available_locales = locales
    end

    it 'interpolates the catalog message with the data' do
      expect(build(:'treasury.insufficient_funds', data: { available: 10 }).message)
        .to eq('Only 10 gold dragons available')
    end

    it 'follows the locale at the time it is read, not when the failure was made' do
      error = build(:'treasury.insufficient_funds', data: { available: 10 })

      I18n.with_locale(:es) { expect(error.message).to eq('Solo quedan 10 dragones de oro') }
      expect(error.message).to eq('Only 10 gold dragons available')
    end

    it 'falls back to the default locale for a locale the entry does not cover' do
      error = build(:'treasury.insufficient_funds', data: { available: 10 })

      I18n.with_locale(:fr) { expect(error.message).to eq('Only 10 gold dragons available') }
    end

    it 'prefers the message given where the failure was made' do
      expect(build(:account_frozen, message: 'Closed for the feast').message).to eq('Closed for the feast')
    end

    it 'prefers an I18n translation over the catalog message' do
      I18n.backend.store_translations(:en, servus: { errors: { account_frozen: 'Frozen by decree' } })

      expect(build(:account_frozen).message).to eq('Frozen by decree')
    ensure
      I18n.backend.reload!
    end

    it 'raises when the data its template names is missing' do
      with_error_catalog(<<~YAML) do
        errors:
          low_funds: { kind: conflict, message: "Only %{available} left" }
      YAML
        expect { build(:low_funds).message }.to raise_error(I18n::MissingInterpolationArgument)
      end
    end

    it 'never uses the description, which is written for the team' do
      with_error_catalog(<<~YAML) do
        errors:
          odd: { kind: conflict, description: Something odd happened. }
      YAML
        expect(build(:odd).message).to eq('Conflict')
      end
    end

    it 'puts the kind in words for a failure that names only a kind' do
      expect(build(kind: :rate_limited).message).to eq('Rate limited')
    end
  end

  describe '#matches?' do
    subject(:error) { build(:'payments.card.declined') }

    it 'matches its exact code' do
      expect(error.matches?(:'payments.card.declined')).to be(true)
    end

    it 'matches any group its code sits under' do
      expect(error.matches?(:'payments.card')).to be(true)
      expect(error.matches?(:payments)).to be(true)
    end

    it 'matches its kind' do
      expect(error.matches?(:payment_required)).to be(true)
    end

    it 'matches the last part of its code, without the groups' do
      expect(error.matches?(:declined)).to be(true)
      expect(error.matches?(:'card.declined')).to be(true)
    end

    it 'does not match a sibling, a partial segment or another kind' do
      expect(error.matches?(:'payments.card.expired')).to be(false)
      expect(error.matches?(:'payments.car')).to be(false)
      expect(error.matches?(:clined)).to be(false)
      expect(error.matches?(:conflict)).to be(false)
    end
  end

  describe '#to_h' do
    it 'holds the code, kind, message and data, and never the description' do
      expect(build(:'treasury.insufficient_funds', data: { available: 10 }).to_h).to eq(
        code: :'treasury.insufficient_funds',
        kind: :unprocessable,
        message: 'Only 10 gold dragons available',
        data: { available: 10 }
      )
    end

    it 'serializes to JSON in the same shape' do
      expect(build(:account_frozen).as_json).to eq(
        'code' => 'account_frozen', 'kind' => 'conflict', 'message' => 'Account is frozen', 'data' => nil
      )
    end
  end

  it 'reads as its code and message' do
    expect(build(:account_frozen).to_s).to eq('account_frozen: Account is frozen')
  end
end
