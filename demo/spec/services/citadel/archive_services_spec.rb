# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Citadel::ArchiveService and its two subclasses — schema inheritance
# =============================================================================
#
# Features exercised:
#   - `schema` called once per kind
#   - A subclass inheriting its parent's schemas, resolver and initializer
#   - A subclass replacing one schema and keeping the other
#   - Guard.passes? on three guards that other services enforce
#   - A service writing through its own `logger`
RSpec.describe Citadel::ArchiveService do
  let(:house) { create(:house, name: "Stark") }

  describe Citadel::CountRavens::Service do
    it "inherits both schemas untouched" do
      expect(described_class.schema_for(:arguments)).to eq(Citadel::ArchiveService.schema_for(:arguments))
      expect(described_class.schema_for(:result)).to eq(Citadel::ArchiveService.schema_for(:result))
    end

    # The resolver and the initializer come from the parent too.
    it "counts a house's ravens" do
      create_list(:raven, 2, house: house)

      expect(described_class.call(house: house.id).data.to_h).to eq(house: "Stark", ravens: 2)
    end

    # The inherited arguments schema is enforced like one declared here.
    it "validates against the inherited arguments schema" do
      expect { described_class.call(houses: house.id) }.to raise_error(Servus::InvalidArgumentsError)
    end
  end

  describe "rescue_from" do
    # The archive adds one declaration to the three it inherits.
    it "adds its own to those of ApplicationService" do
      expect(described_class.rescuable_configs.flat_map(&:exceptions))
        .to include(ActiveRecord::RecordNotFound, Servus::Extensions::Lazily::Errors::NotFoundError)
    end

    # One declaration in ApplicationService names two exception classes.
    it "inherits a declaration that covers several exceptions" do
      allow(House).to receive(:find).and_raise(ActiveRecord::LockWaitTimeout)

      expect(Citadel::CountRavens::Service.call(house: house.id)).to be_service_failure(:upstream_timeout)
    end
  end

  describe Citadel::AssessStanding::Service do
    subject(:assessment) { described_class.call(house: house).data.to_h }

    # A subclass's declaration replaces the parent's for that kind only.
    it "replaces the result schema and keeps the arguments schema" do
      expect(described_class.schema_for(:result)[:required]).to include("solvent")
      expect(described_class.schema_for(:arguments)).to eq(Citadel::ArchiveService.schema_for(:arguments))
    end

    it "leaves the parent's schema as it was" do
      expect(Citadel::ArchiveService.schema_for(:result)[:required]).to eq(%w[house])
    end

    # passes? reports false where enforce! would end a service, and ends
    # nothing itself.
    it "answers every question for a loyal house with gold" do
      create(:vault, house: house)

      expect(assessment).to eq(house: "Stark", loyal: true, neutral: false, attainted: false,
                               sigil_recorded: true, solvent: true)
    end

    it "sees a neutral house, which LoyalHouseGuard.passes? does not pass" do
      house.update!(standing: "neutral")

      expect(assessment).to include(loyal: false, neutral: true)
    end

    it "sees an attainted house, a question no guard asks" do
      house.update!(attainted: true)

      expect(assessment[:attainted]).to be(true)
    end

    it "sees a missing sigil with Citadel::RecordedSigilGuard.passes?" do
      house.update!(sigil: nil)

      expect(assessment[:sigil_recorded]).to be(false)
    end

    it "sees a sealed vault with Ledger::UnsealedVaultGuard.passes?" do
      create(:vault, :sealed, house: house)

      expect(assessment[:solvent]).to be(false)
    end

    it "sees an empty vault with SufficientGoldGuard.passes?" do
      create(:vault, :empty, house: house)

      expect(assessment[:solvent]).to be(false)
    end
  end
end
