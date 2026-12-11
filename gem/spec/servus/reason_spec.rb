# frozen_string_literal: true

RSpec.describe Servus::Reason do
  def build(...) = Servus::Codes.build(...)

  describe 'from a catalog code' do
    subject(:reason) { build(:'treasury.insufficient_funds', data: { available: 10 }) }

    it 'takes its code, kind and entry from the catalog' do
      expect(reason).to have_attributes(
        code: :'treasury.insufficient_funds',
        kind: :unprocessable,
        entry: have_attributes(description: 'The source account cannot cover the transfer amount.')
      )
    end

    it 'wraps its data for accessor access' do
      expect(reason.data.available).to eq(10)
    end

    it 'has no cause unless told so' do
      expect(reason.cause).to be_nil
    end
  end

  describe '#message' do
    around do |example|
      locales                = I18n.available_locales
      I18n.available_locales = %i[en es fr]
      example.run
    ensure
      I18n.available_locales = locales
    end

    it 'interpolates the catalog message with the data' do
      expect(build(:'treasury.insufficient_funds', data: { available: 10 }).message)
        .to eq('Only 10 gold dragons available')
    end

    it 'follows the locale at the time it is read, not when the decline was made' do
      I18n.backend.store_translations(
        :es, servus: { codes: { treasury: { insufficient_funds: 'Solo quedan %{available} dragones de oro' } } }
      )
      reason = build(:'treasury.insufficient_funds', data: { available: 10 })

      messages = [I18n.with_locale(:es) { reason.message }, reason.message]

      expect(messages).to eq(['Solo quedan 10 dragones de oro', 'Only 10 gold dragons available'])
    ensure
      I18n.backend.reload!
    end

    it 'uses the catalog message for a locale with no translation' do
      reason = build(:'treasury.insufficient_funds', data: { available: 10 })

      expect(I18n.with_locale(:fr) { reason.message }).to eq('Only 10 gold dragons available')
    end

    it 'prefers the message given where the decline was made' do
      expect(build(:account_frozen, message: 'Closed for the feast').message).to eq('Closed for the feast')
    end

    it 'prefers an I18n translation over the catalog message' do
      I18n.backend.store_translations(:en, servus: { codes: { account_frozen: 'Frozen by decree' } })

      expect(build(:account_frozen).message).to eq('Frozen by decree')
    ensure
      I18n.backend.reload!
    end

    it 'raises when the data its template names is missing' do
      with_code_catalog(<<~YAML) do
        codes:
          low_funds: { kind: conflict, message: "Only %{available} left" }
      YAML
        expect { build(:low_funds).message }.to raise_error(I18n::MissingInterpolationArgument)
      end
    end

    it 'never uses the description, which is written for the team' do
      with_code_catalog(<<~YAML) do
        codes:
          odd: { kind: conflict, description: Something odd happened. }
      YAML
        expect(build(:odd).message).to eq('Conflict')
      end
    end

    it 'puts the kind in words when the entry has no message' do
      expect(build(:'ledger.unavailable').message).to eq('Unavailable')
    end
  end

  describe '#matches?' do
    subject(:reason) { build(:'payments.card.refused') }

    it 'matches its exact code' do
      expect(reason.matches?(:'payments.card.refused')).to be(true)
    end

    it 'matches the group directly above its code' do
      expect(reason.matches?(:'payments.card')).to be(true)
    end

    it 'matches the top-level group its code sits under' do
      expect(reason.matches?(:payments)).to be(true)
    end

    it 'matches its own kind, given as kind:' do
      expect(reason.matches?(kind: :payment_required)).to be(true)
    end

    it 'does not match another kind' do
      expect(reason.matches?(kind: :conflict)).to be(false)
    end

    it 'does not match a sibling code' do
      expect(reason.matches?(:'payments.card.expired')).to be(false)
    end

    it 'does not match another group' do
      expect(reason.matches?(:ledger)).to be(false)
    end

    it 'refuses the last part of a code on its own' do
      expect { reason.matches?(:refused) }.to raise_error(Servus::Codes::UnknownCodeError)
    end

    it 'refuses a partial segment' do
      expect { reason.matches?(:'payments.car') }.to raise_error(Servus::Codes::UnknownCodeError)
    end

    it 'refuses a kind given as a name, and says it is a kind' do
      expect { reason.matches?(:payment_required) }.to raise_error(Servus::Codes::UnknownCodeError, /It is a kind/)
    end

    it 'needs a name or a kind' do
      expect { reason.matches? }.to raise_error(ArgumentError)
    end

    it 'refuses a name and a kind together' do
      expect { reason.matches?(:payments, kind: :payment_required) }.to raise_error(ArgumentError)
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
