# frozen_string_literal: true

RSpec.describe Servus::Errors do
  describe '.build' do
    it 'builds the error of the entry a full code names' do
      error = described_class.build(:'treasury.insufficient_funds', data: { available: 1 })

      expect(error).to have_attributes(
        code: :'treasury.insufficient_funds',
        kind: :unprocessable,
        entry: be(described_class.catalog[:'treasury.insufficient_funds'])
      )
    end

    it 'knows the kinds the catalog adds' do
      error = with_error_catalog("kinds:\n  legal_hold: 451\nerrors:\n  held: { kind: legal_hold }\n") do
        described_class.build(:held)
      end

      expect(error.kind).to eq(:legal_hold)
    end

    it 'raises for a code that is not in the catalog, suggesting what was meant' do
      expect { described_class.build(:acount_frozen) }
        .to raise_error(Servus::Errors::UnknownCodeError, /:acount_frozen is not a code.*mean :account_frozen\?/)
    end

    it 'refuses a short code, suggesting the full one' do
      expect { described_class.build(:insufficient_funds) }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"treasury.insufficient_funds"\?/)
    end

    it 'refuses a kind, saying it is one' do
      expect { described_class.build(:conflict) }
        .to raise_error(Servus::Errors::UnknownCodeError, /:conflict is not a code.*It is a kind/)
    end

    it 'refuses a message in place of a code' do
      expect { described_class.build('Account not found') }
        .to raise_error(Servus::Errors::UnknownCodeError, /"Account not found" is not a code/)
    end
  end

  describe '.verify_name!' do
    it 'accepts a full code' do
      expect(described_class.verify_name!(:'payments.card.declined')).to eq(:'payments.card.declined')
    end

    it 'accepts a group, as a symbol' do
      expect(described_class.verify_name!('payments.card')).to eq(:'payments.card')
    end

    it 'refuses the last part of a code' do
      expect { described_class.verify_name!(:declined) }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"payments.card.declined"/)
    end
  end

  describe '.verify_kind!' do
    it 'accepts a known kind, as a symbol' do
      expect(described_class.verify_kind!('not_found')).to eq(:not_found)
    end

    it 'refuses an unknown kind' do
      expect { described_class.verify_kind!(:teapot) }.to raise_error(ArgumentError, /:teapot is not a kind/)
    end
  end

  describe '.reload!' do
    around do |example|
      previous = [Servus.config.errors_path, described_class.catalog]
      example.run
    ensure
      Servus.config.errors_path, described_class.catalog = previous
    end

    it 'reads every file a glob matches' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'a.yml'), "errors:\n  alpha: { kind: conflict, message: A }\n")
        FileUtils.mkdir(File.join(dir, 'nested'))
        File.write(File.join(dir, 'nested', 'b.yml'), "errors:\n  beta: { kind: conflict, message: B }\n")
        Servus.config.errors_path = File.join(dir, '**/*.yml')

        expect(described_class.reload!.codes).to include(:alpha, :beta)
      end
    end

    it 'runs with an empty catalog when the default path has no file' do
      Servus.config.errors_path = Servus::Config::DEFAULT_ERRORS_PATH

      expect(described_class.reload!.codes).to be_empty
    end
  end
end
