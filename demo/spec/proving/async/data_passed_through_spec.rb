# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# A call's data as the next service's arguments
# =============================================================================
#
# Proving::Async::ReadyRaven::Service emits :raven_readied_event with the
# default payload, and Proving::Async::RavenReadiedEvent enqueues SendRaven
# with no block. So the data the first service completed with is what the
# second is called with. These examples run the real services, the real Bus
# and real jobs.
RSpec.describe Proving::Async::ReadyRaven::Service do
  let(:house) { create(:house, name: "Mallister") }

  def ready_raven
    described_class.call(house_id: house.id, message: "Sails sighted")
  end

  it "completes: the block-less enqueue takes the call's data" do
    expect(ready_raven).to be_completed
  end

  it "enqueues the reaction with the call's data as its arguments" do
    expect { ready_raven }
      .to call_service(Proving::Async::SendRaven::Service)
      .with(house_id: house.id, message: "Sails sighted")
      .async
  end

  it "sends the raven once the job runs" do
    expect { perform_enqueued_jobs { ready_raven } }
      .to change { Raven.where(house: house, message: "Sails sighted").count }.from(0).to(1)
  end
end
