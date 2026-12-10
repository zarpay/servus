# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# The request context — who acted, carried through calls and events
# =============================================================================
#
# Features exercised:
#   - config.request_context, set in config/initializers/servus.rb
#   - Current.house, set by ApiController from the X-House-Id header
#   - The request id as the correlation id of every call and event
#   - Event metadata carrying the actor and attributes
#
# The service and the event never mention the acting house. The controller
# sets it once, and Servus carries it.
RSpec.describe "The request context" do
  let(:house) { create(:house, name: "Lannister") }
  let(:from_vault) { create(:vault, house: house, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault) }

  def post_transfer(headers: {})
    post "/treasury/transfers",
         params: { from_vault_id: from_vault.id, to_vault_id: to_vault.id, gold_dragons: 10 },
         headers: { "X-Request-Id" => "req-castamere" }.merge(headers),
         as: :json
  end

  it "puts the acting house and the request id in the events' metadata" do
    expect { post_transfer(headers: { "X-House-Id" => house.id.to_s }) }
      .to emit_event(:gold_transferred_event)
      .with_metadata(hash_including(actor: house.to_global_id.to_s, correlation_id: "req-castamere",
                                    attributes: { via: "api" }, service: "Treasury::TransferGold::Service"))
  end

  it "has no actor when no house is acting" do
    expect { post_transfer }
      .to emit_event(:gold_transferred_event)
      .with_metadata(hash_including(actor: nil, correlation_id: "req-castamere"))
  end

  it "gives every call the request id as its correlation id" do
    calls = []
    subscriber = ActiveSupport::Notifications.subscribe("call.servus") { |event| calls << event.payload }

    post_transfer(headers: { "X-House-Id" => house.id.to_s })

    expect(calls.map { |call| call[:correlation_id] }.uniq).to eq(["req-castamere"])
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end
end
