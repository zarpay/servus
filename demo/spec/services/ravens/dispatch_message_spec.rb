# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Ravens::DispatchMessage — error!
# =============================================================================
#
# Features exercised:
#   - `error!`, which raises where `failure` returns
#   - Servus::Failure carrying the failed response and its error
#   - Default keyword arguments on a service
RSpec.describe Ravens::DispatchMessage::Service do
  let(:house) { create(:house) }

  it "sends a raven to the default destination" do
    result = described_class.call(house_id: house.id, message: "Winter is coming")

    expect(result).to be_service_success
    expect(Raven.find(result.data.raven_id).destination).to eq("kings_landing")
  end

  describe "error!" do
    subject(:dispatch) do
      described_class.call(house_id: house.id, message: "Help", destination: "beyond_the_wall")
    end

    it "raises Servus::Failure" do
      expect { dispatch }.to raise_error(Servus::Failure)
    end

    # The exception carries what `failure` would have returned.
    it "carries the failed response and its error" do
      expect { dispatch }.to raise_error(Servus::Failure) do |failure|
        expect(failure.response).to be_service_failure(:"ravens.unreachable")
        expect(failure.error.data).to eq(destination: "beyond_the_wall")
      end
    end

    it "sends no raven" do
      expect { dispatch }.to raise_error(Servus::Failure)
      expect(Raven.count).to eq(0)
    end
  end
end
