# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Ravens::DispatchMessage — error!
# =============================================================================
#
# Features exercised:
#   - `error!`, which raises where `failure` returns
#   - Servus::Failure carrying the failed response and its error
#   - A `default` in the arguments schema, used when the argument is left out
#   - An argument the schema does not list, refused with ArgumentError
#   - The private reader Servus defines for each argument
RSpec.describe Ravens::DispatchMessage::Service do
  let(:house) { create(:house) }

  describe "arguments" do
    # `destination` has a `default` in the schema. Servus sets it when the
    # caller leaves the argument out.
    it "sends a raven to the default destination" do
      result = described_class.call(house_id: house.id, message: "Winter is coming")

      expect(result).to be_service_success
      expect(Raven.find(result.data.raven_id).destination).to eq("kings_landing")
    end

    # The schema lists every argument the service takes. Anything else is
    # refused, as Ruby refuses a keyword a method does not have.
    it "raises ArgumentError for an argument its schema does not list" do
      expect { described_class.call(house_id: house.id, message: "Winter is coming", urgency: "high") }
        .to raise_error(ArgumentError, "unknown keyword: :urgency")
    end

    # Each property gets a reader, private so callers cannot read a
    # service's arguments back.
    it "reads each argument through a private reader" do
      described_class.call(house_id: house.id, message: "Winter is coming")

      expect(described_class.private_method_defined?(:destination)).to be(true)
      expect(described_class.public_method_defined?(:destination)).to be(false)
    end
  end

  describe "error!" do
    subject(:dispatch) do
      described_class.call(house_id: house.id, message: "Help", destination: "beyond_the_wall")
    end

    it "raises Servus::Failure" do
      expect { dispatch }.to raise_error(Servus::Failure)
    end

    # The exception carries a failed response: a code and a message, no data.
    it "carries the failed response and its error, without data" do
      expect { dispatch }.to raise_error(Servus::Failure, "ravens.beyond_the_wall: No raven flies beyond the Wall") do |failure|
        expect(failure.response).to be_service_failure(:"ravens.beyond_the_wall")
        expect(failure.error.data).to be_nil
      end
    end

    it "sends no raven" do
      expect { dispatch }.to raise_error(Servus::Failure)
      expect(Raven.count).to eq(0)
    end
  end
end
