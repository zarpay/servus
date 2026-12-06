# frozen_string_literal: true

RSpec.describe Servus::Errors do
  describe '.build' do
    it 'resolves a short code from the namespace of the class it is given' do
      service = stub_const('Treasury::Transfers::Create::Service', Class.new(Servus::Base))

      expect(described_class.build(:insufficient_funds, data: { available: 1 }, from: service).code)
        .to eq(:'treasury.insufficient_funds')
    end

    it 'takes a name that is not a code as a kind' do
      error = described_class.build(:not_found, message: 'No such account')

      expect(error.code).to eq(:not_found)
      expect(error.kind).to eq(:not_found)
      expect(error.entry).to be_nil
    end

    it 'accepts kind: for a failure that names no code' do
      expect(described_class.build(kind: :conflict, message: 'Closed').kind).to eq(:conflict)
    end

    it 'knows the kinds the catalog adds' do
      expect(described_class.build(kind: :payment_required).kind).to eq(:payment_required)
    end

    it 'raises for a name that is neither a code nor a kind, suggesting what was meant' do
      expect { described_class.build(:acount_frozen) }
        .to raise_error(Servus::Errors::UnknownCodeError, /:acount_frozen is not a code.*Did you mean :account_frozen\?/)
    end

    it 'suggests the full code for a short code used outside its namespace' do
      expect { described_class.build(:insufficient_funds) }
        .to raise_error(Servus::Errors::UnknownCodeError, /Did you mean :"treasury.insufficient_funds"\?/)
    end

    it 'raises for an unknown kind' do
      expect { described_class.build(kind: :teapot) }.to raise_error(ArgumentError, /unknown kind :teapot. Known: invalid/)
    end

    it 'refuses a message in place of a code, and says where the message goes' do
      expect { described_class.build('Account not found') }
        .to raise_error(ArgumentError, /named by a code, as a Symbol.*Pass the text as message:/)
    end

    it 'refuses a failure that names nothing' do
      expect { described_class.build(message: 'Oops') }.to raise_error(ArgumentError, /needs a code, or a kind:/)
    end

    it 'refuses a code together with kind:' do
      expect { described_class.build(:account_frozen, kind: :conflict) }.to raise_error(ArgumentError, /not both/)
    end

    context 'with a strict catalog', :strict_catalog do
      it 'still accepts a catalogued code' do
        expect(described_class.build(:account_frozen).code).to eq(:account_frozen)
      end

      it 'refuses a failure that names only a kind' do
        expect { described_class.build(kind: :conflict) }
          .to raise_error(Servus::Errors::UncataloguedError, /names no catalogued code/)
        expect { described_class.build(:conflict) }.to raise_error(Servus::Errors::UncataloguedError)
      end
    end
  end

  describe '.namespace_of' do
    it 'is the path of the modules that enclose the class' do
      service = stub_const('Treasury::TransferGold::Service', Class.new)

      expect(described_class.namespace_of(service)).to eq('treasury.transfer_gold')
    end

    it 'is empty for a top-level class and nil for an anonymous one' do
      expect(described_class.namespace_of(stub_const('TopLevelThing', Class.new))).to eq('')
      expect(described_class.namespace_of(Class.new)).to be_nil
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

    it 'raises when a configured path matches no file' do
      Servus.config.errors_path = '/nonexistent/errors.yml'

      expect { described_class.reload! }.to raise_error(Servus::Errors::InvalidCatalogError, /matches no file/)
    end

    it 'runs with only the built-in errors when the default path has no file' do
      Servus.config.errors_path = Servus::Config::DEFAULT_ERRORS_PATH

      expect(described_class.reload!.codes).to all(satisfy { |code| code.to_s.start_with?('servus.') })
    end

    it 'logs the catalog warnings' do
      Dir.mktmpdir do |dir|
        File.write(File.join(dir, 'errors.yml'), "errors:\n  quiet: { kind: conflict }\n")
        Servus.config.errors_path = File.join(dir, 'errors.yml')
        logger = instance_spy(Logger)
        allow(Servus).to receive(:logger).and_return(logger)

        described_class.reload!

        expect(logger).to have_received(:warn).with(/quiet has no message for the default locale/)
      end
    end
  end
end
