# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Servus::Railtie do
  after { Servus::Events::Bus.clear }

  # A reload leaves the old class behind as a descendant of Servus::Event,
  # still answering to its name; the constant now names the new class.
  it 'registers events, skipping a class left over from before a reload' do
    stale = Class.new(Servus::Event)
    stale.define_singleton_method(:name) { 'RailtieReloaded' }
    stub_const('RailtieReloaded', Class.new(Servus::Event))
    Servus::Events::Bus.clear

    described_class.register_events

    expect(Servus::Events::Bus.event_for(:railtie_reloaded)).to be(RailtieReloaded)
  end
end
