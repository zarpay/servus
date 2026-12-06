# frozen_string_literal: true

require 'spec_helper'
require 'fileutils'
require 'tmpdir'
require 'rails/generators'
require 'generators/servus/install/install_generator'

RSpec.describe Servus::Generators::InstallGenerator do
  let(:tmp_root) { Dir.mktmpdir('servus-generator-spec') }
  let(:catalog_path) { File.join(tmp_root, 'config/servus/errors.yml') }
  let(:initializer_path) { File.join(tmp_root, 'config/initializers/servus.rb') }

  before { described_class.start([], destination_root: tmp_root) }

  after { FileUtils.rm_rf(tmp_root) }

  it 'writes an error catalog where Servus reads one by default' do
    expect(File).to exist(catalog_path)
  end

  it 'writes a catalog that loads as it is' do
    codes = Servus::Errors::Catalog.load([catalog_path]).codes

    expect(codes).to all(satisfy { |code| code.to_s.start_with?('servus.') })
  end

  it 'writes an initializer that changes nothing until it is edited' do
    expect { load initializer_path }.not_to(change { Servus.config.error_catalog })
  end
end
