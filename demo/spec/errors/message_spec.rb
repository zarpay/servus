# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# An error's message — the corners
# =============================================================================
#
# Features exercised:
#   - A catalog message translated in a locale file, read in a locale that
#     has no translation
#   - A catalog message that is not a String, refused
#   - A message whose template names data the failure did not carry
#   - A message read more than once, in different locales
#
# spec/services/iron_bank/loans/request_spec.rb proves the order the message
# sources are tried in. This file is what happens at the edges of one source.
#
# -----------------------------------------------------------------------------
# Why the message is not stored
# -----------------------------------------------------------------------------
#
# An error keeps its code and its data, and builds the message when it is
# read. So one failure can be logged in English and rendered in Spanish, and a
# failure that crossed a job boundary is worded for whoever finally reads it.
RSpec.describe "a catalog message" do
  let(:directory) { Dir.mktmpdir("servus-messages") }

  around do |example|
    path, loaded = Servus.config.errors_path, Servus::Errors.catalog
    example.run
  ensure
    Servus.config.errors_path = path
    Servus::Errors.catalog = loaded
    FileUtils.rm_rf(directory)
  end

  def catalog(yaml)
    File.write(File.join(directory, "errors.yml"), yaml)
    Servus.config.errors_path = File.join(directory, "errors.yml")
    Servus::Errors.reload!
  end

  # A catalog message is one String, in the default language. Its
  # translations live in the locale files, under servus.errors.<code>.
  describe "a message translated in a locale file" do
    let(:sealed) { Citadel::ConsultRecords::Service.call(house_id: create(:vault, sealed: true).house_id).error }

    # config/servus/errors/citadel.yml has the English; config/locales/es.yml
    # has the Spanish.
    it "is read in the current locale" do
      expect(I18n.with_locale(:es) { sealed.message }).to start_with("La bóveda")
    end

    # The same error object, read twice.
    it "is resolved each time it is read" do
      expect(sealed.message).to start_with("The vault")
      expect(I18n.with_locale(:es) { sealed.message }).to start_with("La bóveda")
    end

    # ledger.vault_sealed has no Spanish translation.
    it "falls back to the catalog's message in a locale with no translation" do
      expect(I18n.with_locale(:es) { Servus::Errors.build(:"ledger.vault_sealed").message })
        .to eq("The ledger of a sealed vault cannot be read")
    end

    # The 1.x form, a Hash of locales, stops the catalog from loading and says
    # where the translations go instead.
    it "is refused in the catalog as a Hash of locales" do
      expect { catalog("errors:\n  gate_shut:\n    kind: conflict\n    message:\n      en: The gate is shut\n") }
        .to raise_error(Servus::Errors::InvalidCatalogError,
                        /gate_shut has a message that is not a String.*servus\.errors\.gate_shut/)
    end
  end

  describe "a template that names data" do
    before { catalog("errors:\n  gate_shut:\n    kind: conflict\n    message: \"The %{gate} gate is shut\"\n") }

    it "is filled from the failure's data" do
      expect(Servus::Errors.build(:gate_shut, data: { gate: "Dragon" }).message).to eq("The Dragon gate is shut")
    end

    # This entry declares no data schema, so nothing stopped the failure being
    # built without `gate`. Reading its message raises rather than printing a
    # hole. An entry that interpolates should require the data it names, as
    # every entry in this app's catalog does: then the service raises
    # InvalidResultError at the failure, not later at the reader.
    it "raises when the failure did not carry it" do
      expect { Servus::Errors.build(:gate_shut).message }.to raise_error(I18n::MissingInterpolationArgument)
    end

    it "is not read at all when the failure brings its own message" do
      expect(Servus::Errors.build(:gate_shut, message: "Shut.").message).to eq("Shut.")
    end
  end

  describe "an entry's description" do
    before { catalog("errors:\n  gate_shut:\n    kind: conflict\n    description: Raised after curfew.\n") }

    # It is a note for the team, readable on the entry and never shown.
    it "is on the entry, and is not the message" do
      error = Servus::Errors.build(:gate_shut)

      expect(error.entry.description).to eq("Raised after curfew.")
      expect(error.message).to eq("Conflict")
    end
  end
end
