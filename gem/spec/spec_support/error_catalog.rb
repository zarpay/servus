# frozen_string_literal: true

require 'tempfile'

# The suite runs with the catalog in spec/fixtures/errors.yml. An example that
# needs a different one writes it inline with `with_error_catalog`.
Servus.config.errors_path = File.expand_path('../fixtures/errors.yml', __dir__)

module ErrorCatalogHelpers
  # Runs the block with a catalog read from the given YAML documents.
  def with_error_catalog(*documents)
    paths = documents.map { |document| write_catalog(document) }
    previous = Servus::Errors.catalog
    Servus::Errors.catalog = Servus::Errors::Catalog.load(paths)
    yield Servus::Errors.catalog
  ensure
    Servus::Errors.catalog = previous
    paths&.each { |path| File.unlink(path) }
  end

  def write_catalog(document)
    file = Tempfile.create(['errors', '.yml'])
    file.write(document)
    file.close
    file.path
  end
end

RSpec.configure do |config|
  config.include ErrorCatalogHelpers

  config.around(:each, :strict_catalog) do |example|
    Servus.config.error_catalog = :strict
    example.run
  ensure
    Servus.config.error_catalog = :open
  end
end
