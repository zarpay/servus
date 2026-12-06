# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'the error catalog in a Rails application' do
  it 'resolves relative catalog paths from Rails.root' do
    expect(Servus.config.root.to_s).to eq(Rails.root.to_s)
  end

  it 'watches the catalog files, so an edit reloads them in development' do
    expect(Rails.application.config.watchable_files).to include(*Servus::Errors.files)
  end

  it 'reads the catalog again when the application reloads' do
    Servus::Errors.catalog = Servus::Errors::Catalog.load([])

    Rails.application.reloader.reload!

    expect(Servus::Errors.catalog.codes).to include(:account_frozen)
  end
end
