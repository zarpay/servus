# frozen_string_literal: true

require "rails_helper"
require "minitest"
require "servus/testing/minitest"

# =============================================================================
# Servus::Testing::Minitest — the test helpers as Minitest assertions
# =============================================================================
#
# Features exercised:
#   - assert_completed and assert_declined, by code, kind and data
#   - assert_emits_event and refute_emits_event
#   - assert_service_called and refute_service_called, for call and call_async
#   - assert_service_error
#   - assert_schema
#   - The message a failed assertion gives
#
# This app's suite is RSpec. To show the assertions against the same services,
# each example below builds a Minitest::Test that includes
# Servus::Testing::Minitest, runs one test in it, and reads the result.
RSpec.describe Servus::Testing::Minitest do
  let(:from_vault) { create(:vault, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault, gold_dragons: 0) }

  # Runs the block as the body of one Minitest test and returns its result.
  def run_test(&body)
    test_case = Class.new(Minitest::Test) do
      include Servus::Testing::Minitest

      define_method(:test_body, &body)
    end

    test_case.new("test_body").run
  end

  def transfer(amount)
    Treasury::TransferGold::Service.call(from_vault_id: from_vault.id, to_vault_id: to_vault.id, gold_dragons: amount)
  end

  it "asserts a completed call" do
    result = transfer(250)

    expect(run_test { assert_completed result }).to be_passed
  end

  it "asserts a decline by code, by kind and with its data" do
    result = transfer(99_999)

    outcome = run_test do
      assert_declined result
      assert_declined result, :"treasury.insufficient_gold"
      assert_declined result, :treasury, kind: :unprocessable
      assert_declined result, data: { balance: 1_000, needed: 99_999 }
    end

    expect(outcome).to be_passed
  end

  it "fails with what the outcome was instead" do
    result = transfer(99_999)

    outcome = run_test { assert_completed result }

    expect(outcome).not_to be_passed
    expect(outcome.failure.message)
      .to eq("expected a completed response, but it declined with reason: Vault holds 1000 dragons, needs 99999")
  end

  it "asserts an event was emitted, and returns it" do
    spec = self

    outcome = run_test do
      event = assert_emits_event(:gold_transferred_event) { spec.transfer(250) }

      assert_equal 250, event.payload[:transferred]
      refute_emits_event(:transfer_declined_event) { spec.transfer(250) }
    end

    expect(outcome).to be_passed
  end

  it "asserts one service called another, now or in a job" do
    house = create(:house)
    create(:house)

    outcome = run_test do
      assert_service_called(Ravens::DispatchMessage::Service, async: true) do
        Ravens::BroadcastDecree::Service.call(house_id: house.id, message: "The king is dead")
      end
      refute_service_called(Ravens::DispatchMessage::Service) do
        Ravens::BroadcastDecree::Service.call(house_id: house.id, message: "The king is dead")
      end
    end

    expect(outcome).to be_passed
  end

  it "asserts a guard's Servus::Error outside a service" do
    vault = from_vault

    outcome = run_test do
      error = assert_service_error(:"treasury.insufficient_gold", kind: :unprocessable) do
        SufficientGoldGuard.enforce!(vault: vault, amount: 5_000)
      end

      assert_equal 422, error.status
    end

    expect(outcome).to be_passed
  end

  it "asserts a class declares a schema" do
    outcome = run_test do
      assert_schema Treasury::TransferGold::Service, :arguments
      assert_schema GoldTransferredEvent, :payload
    end

    expect(outcome).to be_passed
  end
end
