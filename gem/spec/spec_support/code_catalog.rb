# frozen_string_literal: true

require 'tempfile'

# The suite runs with the catalog in spec/fixtures/codes.yml. An example that
# needs a different one writes it inline with `with_code_catalog`.
Servus.config.codes_path = File.expand_path('../fixtures/codes.yml', __dir__)

module CodeCatalogHelpers
  # Runs the block with a catalog read from the given YAML documents.
  def with_code_catalog(*documents)
    paths                 = documents.map { |document| write_catalog(document) }
    previous              = Servus::Codes.catalog
    Servus::Codes.catalog = Servus::Codes::Catalog.load(paths)
    yield Servus::Codes.catalog
  ensure
    Servus::Codes.catalog = previous
    paths&.each { |path| File.unlink(path) }
  end

  def write_catalog(document)
    file = Tempfile.create(['codes', '.yml'])
    file.write(document)
    file.close
    file.path
  end
end

RSpec.configure do |config|
  config.include CodeCatalogHelpers
end
