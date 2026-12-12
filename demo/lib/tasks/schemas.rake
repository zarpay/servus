# frozen_string_literal: true

# bin/rails schemas:export
#
# Prints the shared fragments and every service's compiled schemas as JSON.
# See lib/schema_catalog.rb.
namespace :schemas do
  desc "Print every schema the app declares as JSON"
  task export: :environment do
    puts JSON.pretty_generate(SchemaCatalog.to_h)
  end
end
