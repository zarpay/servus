# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Bus.subscribe_all — hearing every event, and a subscriber that breaks
# =============================================================================
#
# The spymaster listens to everything. A subscriber gets the event's name, its
# payload and its metadata. One that raises is logged and reported to
# Rails.error, and neither the code that emitted nor the other subscribers
# notice.
RSpec.describe "Servus::Events::Bus.subscribe_all" do
  let(:house) { create(:house) }
  let(:subscriptions) { [] }

  after { subscriptions.each { |subscription| ActiveSupport::Notifications.unsubscribe(subscription) } }

  def subscribe(&block)
    subscriptions << Servus::Events::Bus.subscribe_all(&block)
    subscriptions.last
  end

  def call_banners(swords: 300, **args)
    Proving::Async::CallBanners::Service.call(house_id: house.id, swords: swords, **args)
  end

  describe "what a subscriber is given" do
    it "gives the name, the payload and the metadata of each event" do
      heard = []
      subscribe { |name, payload, metadata| heard << [name, payload, metadata.class] }

      call_banners(proclaimed: false)

      expect(heard).to eq([
        [:proving_async_banners_called, { house_id: house.id, swords: 300, banners: 3 }, Servus::Events::Metadata],
        [:proving_async_quiet_muster, { house_id: house.id }, Servus::Events::Metadata]
      ])
    end

    it "hears events from services, from SomeEvent.emit and from declines" do
      heard = []
      subscribe { |name, *| heard << name }

      call_banners
      call_banners(swords: 1)
      Proving::Async::QuietMusterEvent.emit(house_id: house.id)

      expect(heard).to eq(%i[proving_async_banners_called proving_async_muster_refused proving_async_quiet_muster])
    end

    # The payload a subscriber gets is the one the reactions were built from,
    # without the metadata in it.
    it "keeps the metadata out of the payload" do
      payloads = []
      subscribe { |_name, payload, _metadata| payloads << payload }

      Servus.with_context(actor: "gid://demo/House/1") { call_banners }

      expect(payloads.sole.keys).to eq(%i[house_id swords banners])
    end

    it "is told of an event after its reactions are enqueued" do
      enqueued_when_heard = nil
      subscribe { |*| enqueued_when_heard = enqueued_jobs.size }

      call_banners

      expect(enqueued_when_heard).to eq(1)
    end

    it "stops hearing events once unsubscribed" do
      heard = []
      subscription = subscribe { |name, *| heard << name }

      ActiveSupport::Notifications.unsubscribe(subscription)
      call_banners

      expect(heard).to be_empty
    end
  end

  describe "a subscriber that raises" do
    let(:errors) { [] }
    let(:error_subscriber) do
      Class.new do
        def initialize(errors) = @errors = errors
        def report(error, handled:, severity:, context:, source: nil) = @errors << [error, handled, source]
      end.new(errors)
    end

    before do
      subscribe { |*| raise ArgumentError, "a raven with no message" }
      Rails.error.subscribe(error_subscriber)
    end

    after { Rails.error.unsubscribe(error_subscriber) }

    it "does not reach the service that emitted" do
      expect(call_banners).to be_completed
    end

    it "does not stop the reactions" do
      expect { call_banners }.to have_enqueued_job(Proving::Async::ProvisionHost::ServiceJob)
    end

    it "does not stop the subscribers after it" do
      heard = []
      subscribe { |name, *| heard << name }

      call_banners

      expect(heard).to eq([:proving_async_banners_called])
    end

    it "does not stop a plain ActiveSupport::Notifications subscriber to the event" do
      heard = []
      subscriptions << ActiveSupport::Notifications.subscribe("servus.events.proving_async_banners_called") do |event|
        heard << event.payload.except(:metadata)
      end

      call_banners

      expect(heard).to eq([{ house_id: house.id, swords: 300, banners: 3 }])
    end

    # Written to Servus's logger: config.logger here, Rails.logger when unset.
    it "is logged as an error with the error's class and message" do
      log = StringIO.new

      with_servus_config(logger: ActiveSupport::Logger.new(log)) { call_banners }

      expect(log.string).to include("Servus event subscriber raised ArgumentError: a raven with no message")
    end

    it "is reported to Rails.error as handled, from servus.events" do
      call_banners

      error, handled, source = errors.sole
      expect(error).to be_a(ArgumentError).and have_attributes(message: "a raven with no message")
      expect([handled, source]).to eq([true, "servus.events"])
    end

    it "is reported once per event" do
      call_banners(proclaimed: false)

      expect(errors.size).to eq(2)
    end
  end

  # A subscriber made with ActiveSupport::Notifications.subscribe is not
  # guarded: what it raises reaches the emitter, after the reactions were
  # enqueued.
  describe "a plain ActiveSupport::Notifications subscriber that raises" do
    before do
      subscriptions << ActiveSupport::Notifications.subscribe("servus.events.proving_async_banners_called") do
        raise ArgumentError, "unguarded"
      end
    end

    it "reaches the service that emitted" do
      expect { call_banners }.to raise_error(ArgumentError, "unguarded")
    end

    it "has let the reactions be enqueued first" do
      expect do
        expect { call_banners }.to raise_error(ArgumentError)
      end.to have_enqueued_job(Proving::Async::ProvisionHost::ServiceJob)
    end
  end
end
