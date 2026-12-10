# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Servus's test helpers, used the way this app's own specs would use them
# =============================================================================
#
# Features exercised:
#   - be_service_success, and its failure messages
#   - be_service_failure: any failure, full code, group, kind:, with_data
#     (exact and hash_including), with_message, negated, and the failure
#     message for each mismatch
#   - raise_service_failure: code, group, kind:, negated, its message
#   - call_service: sync and .async, .with before or after .async,
#     set(...).call_async, not_to when it is not called, and the message
#     naming the calls it saw
#   - emit_event: with, with_metadata, negated
#   - servus_success_response / servus_failure_response, stubbing a nested
#     service so the caller's own logic is tested
RSpec.describe "Proving::Tooling with Servus's test helpers" do
  let(:herald) { Proving::Tooling::Herald::Service }
  let(:inspect_vault) { Proving::Tooling::InspectVault::Service }
  let(:vault) { create(:vault, gold_dragons: 40) }
  let(:sealed) { create(:vault, :sealed) }

  # The message a matcher fails with for `actual` (a value, or a proc for
  # a block matcher), as RSpec would print it. Read from the matcher, since
  # this suite aggregates failures rather than raising them.
  def failure_message_of(matcher, actual, negated: false)
    if negated
      raise "the negated expectation passed" unless matcher.matches?(actual)

      matcher.failure_message_when_negated
    else
      raise "the expectation passed" if matcher.matches?(actual)

      matcher.failure_message
    end
  end

  describe "be_service_success" do
    it "passes for a success" do
      expect(inspect_vault.call(vault: vault)).to be_service_success
    end

    it "says what the failure was when it fails" do
      message = failure_message_of(be_service_success, inspect_vault.call(vault: sealed))

      expect(message).to eq("expected a successful response, but got failure with error: The seal on vault #{sealed.id} is broken")
    end

    it "says what it was given instead of a Response" do
      message = failure_message_of(be_service_success, vault)

      expect(message).to eq("expected a Servus::Response, got Vault")
    end

    it "passes negated for a failure" do
      expect(inspect_vault.call(vault: sealed)).not_to be_service_success
    end
  end

  describe "be_service_failure" do
    subject(:result) { inspect_vault.call(vault: vault, needed: 41) }

    it "passes for any failure" do
      expect(result).to be_service_failure
    end

    it "matches the full code, the group and the kind" do
      expect(result).to be_service_failure(:"proving.tooling.purse_too_light")
      expect(result).to be_service_failure(:"proving.tooling")
      expect(result).to be_service_failure(:proving)
      expect(result).to be_service_failure(kind: :unprocessable)
      expect(result).to be_service_failure(:"proving.tooling", kind: :unprocessable)
    end

    it "matches the data exactly or in part" do
      expect(result).to be_service_failure.with_data(held: 40, needed: 41)
      expect(result).to be_service_failure.with_data(hash_including(needed: 41))
      expect(result).to be_service_failure.with_data(held: a_value < 41, needed: 41)
    end

    it "matches the message, and both chains together" do
      expect(result).to be_service_failure(:"proving.tooling.purse_too_light")
        .with_message("The purse holds 40 dragons, 41 are needed")
        .with_data(held: 40, needed: 41)
    end

    it "passes negated for another code or a success" do
      expect(result).not_to be_service_failure(:"proving.tooling.seal_broken")
      expect(result).not_to be_service_failure(kind: :conflict)
      expect(inspect_vault.call(vault: vault)).not_to be_service_failure
    end

    it "refuses a name that is neither a code nor a group" do
      expect { expect(result).to be_service_failure(:purse_too_light) }
        .to raise_error(Servus::Errors::UnknownCodeError)
    end

    it "refuses a kind it does not know" do
      expect { expect(result).to be_service_failure(kind: :heavy) }.to raise_error(ArgumentError, /not a kind/)
    end

    describe "its failure messages" do
      it "names the code and kind it got, for another code" do
        message = failure_message_of(be_service_failure(:"proving.tooling.seal_broken"), result)

        expect(message).to eq(
          "expected a failure matching :\"proving.tooling.seal_broken\", got code :\"proving.tooling.purse_too_light\" (kind :unprocessable)"
        )
      end

      it "names them for another kind" do
        message = failure_message_of(be_service_failure(kind: :conflict), result)

        expect(message).to eq("expected a failure of kind :conflict, got code :\"proving.tooling.purse_too_light\" (kind :unprocessable)")
      end

      it "names the data it got" do
        message = failure_message_of(be_service_failure.with_data(held: 1), result)

        expect(message).to eq("expected error data {:held=>1}, got {:held=>40, :needed=>41}").or eq("expected error data {held: 1}, got {held: 40, needed: 41}")
      end

      it "names the message it got" do
        message = failure_message_of(be_service_failure.with_message("Light purse"), result)

        expect(message).to eq('expected error message "Light purse", got "The purse holds 40 dragons, 41 are needed"')
      end

      it "says a success is not a failure" do
        message = failure_message_of(be_service_failure, inspect_vault.call(vault: vault))

        expect(message).to eq("expected a failure response, but got success")
      end
    end
  end

  describe "raise_service_failure" do
    it "matches a guard's failure outside a service, by code, group and kind" do
      enforce = -> { Proving::Tooling::SealIntactGuard.enforce!(vault: sealed) }

      expect(&enforce).to raise_service_failure(:"proving.tooling.seal_broken")
      expect(&enforce).to raise_service_failure(:"proving.tooling")
      expect(&enforce).to raise_service_failure(kind: :conflict)
      expect(&enforce).to raise_service_failure(:"proving.tooling", kind: :conflict)
    end

    # RSpec refuses to combine two raise_error matchers with `.and` ("cannot
    # be combined in a compound expectation because they both expect a call
    # stack jump"): the block runs once, and the exception stops at the
    # first. raise_service_failure does not declare expects_call_stack_jump?,
    # so RSpec lets it combine, and the matchers after the first report that
    # nothing was raised.
    it "refuses a compound expectation, as raise_error does" do
      pending "gem bug: raise_service_failure does not declare expects_call_stack_jump?, so .and passes it nothing"

      expect {
        expect { Proving::Tooling::SealIntactGuard.enforce!(vault: sealed) }
          .to raise_service_failure(:"proving.tooling.seal_broken")
          .and raise_service_failure(kind: :conflict)
      }.to raise_error(ArgumentError, /call stack jump/)
    end

    it "passes negated when nothing is raised" do
      expect { Proving::Tooling::SealIntactGuard.enforce!(vault: vault) }.not_to raise_service_failure
    end

    it "lets another exception through" do
      expect {
        expect { Proving::Tooling::SealIntactGuard.enforce!(vault: nil) }.to raise_service_failure
      }.to raise_error(Servus::InvalidArgumentsError)
    end

    it "says what was raised, or that nothing was" do
      wrong = failure_message_of(raise_service_failure(kind: :not_found), -> { Proving::Tooling::SealIntactGuard.enforce!(vault: sealed) })
      none  = failure_message_of(raise_service_failure(:"proving.tooling"), -> { Proving::Tooling::SealIntactGuard.enforce!(vault: vault) })

      expect(wrong).to eq("expected a Servus::Failure of kind :not_found to be raised, but :\"proving.tooling.seal_broken\" (kind :conflict) was raised")
      expect(none).to eq("expected a Servus::Failure matching :\"proving.tooling\" to be raised, but nothing was raised")
    end
  end

  describe "call_service" do
    # A service that enqueues the Herald, the way a controller or another
    # service would.
    let(:town_crier) do
      Class.new(ApplicationService) do
        schema arguments: {
          type: "object",
          properties: { vault_id: { "type" => "integer" }, urgent: { "type" => "boolean", "default" => false } }
        }

        def call
          scheduled = urgent ? Proving::Tooling::Herald::Service.set(queue: :urgent) : Proving::Tooling::Herald::Service
          scheduled.call_async(vault_id: vault_id, proclamation: "The King is dead")
          success(nil)
        end
      end
    end

    before { stub_const("Proving::Tooling::TownCrier", town_crier) }

    it "sees call_async, with .with after .async" do
      expect { Proving::Tooling::TownCrier.call(vault_id: vault.id) }
        .to call_service(herald).async.with(vault_id: vault.id, proclamation: "The King is dead")
    end

    it "sees call_async, with .with before .async" do
      expect { Proving::Tooling::TownCrier.call(vault_id: vault.id) }
        .to call_service(herald).with(hash_including(proclamation: /King/)).async
    end

    it "sees set(...).call_async, and .with names only the service's arguments" do
      expect { Proving::Tooling::TownCrier.call(vault_id: vault.id, urgent: true) }
        .to call_service(herald).async.with(vault_id: vault.id, proclamation: "The King is dead")
    end

    it "keeps the job from being enqueued" do
      expect {
        expect { Proving::Tooling::TownCrier.call(vault_id: vault.id) }.to call_service(herald).async
      }.not_to have_enqueued_job(Proving::Tooling::Herald::ServiceJob)
    end

    it "passes negated when the service is not called" do
      expect { inspect_vault.call(vault: vault) }.not_to call_service(herald).async
      expect { inspect_vault.call(vault: vault) }.not_to call_service(herald)
    end

    it "passes negated when it is called with other arguments" do
      expect { Proving::Tooling::TownCrier.call(vault_id: vault.id) }
        .not_to call_service(herald).async.with(hash_including(proclamation: "Long live the King"))
    end

    # call_async is not .call: the sync matcher does not see it.
    it "does not take call_async for a synchronous call" do
      expect { Proving::Tooling::TownCrier.call(vault_id: vault.id) }.not_to call_service(herald)
    end

    it "names the calls it saw when the arguments differ" do
      message = failure_message_of(
        call_service(herald).async.with(vault_id: 0, proclamation: "The King is dead"),
        -> { Proving::Tooling::TownCrier.call(vault_id: vault.id) }
      )

      expect(message).to start_with("expected Proving::Tooling::Herald::Service to receive call_async with")
      expect(message).to include("but it was called with")
      expect(message).to include("vault_id").and include(vault.id.to_s)
    end

    it "says it was not called" do
      message = failure_message_of(call_service(herald).async, -> { inspect_vault.call(vault: vault) })

      expect(message).to eq("expected Proving::Tooling::Herald::Service to receive call_async, but it was not called")
    end

    it "names the calls it saw when negated" do
      message = failure_message_of(call_service(herald).async, -> { Proving::Tooling::TownCrier.call(vault_id: vault.id) }, negated: true)

      expect(message).to start_with("expected Proving::Tooling::Herald::Service not to receive call_async, but it was called with")
    end

    it "sees a synchronous nested call when the caller does not read the result" do
      service = Class.new(ApplicationService) do
        def call
          Proving::Tooling::InspectVault::Service.call(vault: 1)
          success(nil)
        end
      end
      stub_const("Proving::Tooling::Careless", service)

      expect { Proving::Tooling::Careless.call }.to call_service(inspect_vault).with(vault: 1)
    end

    # The sync matcher stubs .call to return nil, so the Herald, which reads
    # the inspection's result, raises NoMethodError inside the block and
    # the example errors rather than passing or failing.
    it "sees the Herald call InspectVault" do
      pending "gem bug: call_service (sync) stubs .call to return nil, so a caller that reads the result raises NoMethodError"

      expect { herald.call(vault_id: vault.id, proclamation: "Hear me") }
        .to call_service(inspect_vault).with(vault: vault.id)
    end
  end

  describe "emit_event" do
    it "sees the Herald's event, its payload and its metadata" do
      expect { herald.call(vault_id: vault.id, proclamation: "Hear me") }
        .to emit_event(Proving::Tooling::ProclamationReadEvent)
        .with(vault_id: vault.id, proclamation: "Hear me")
        .with_metadata(hash_including(name: :proclamation_read_event))
    end

    it "passes negated when the Herald fails" do
      expect { herald.call(vault_id: sealed.id, proclamation: "Hear me") }.not_to emit_event(:proclamation_read_event)
    end

    it "names the events it saw when the payload differs" do
      message = failure_message_of(
        emit_event(:proclamation_read_event).with(hash_including(proclamation: "Whisper")),
        -> { herald.call(vault_id: vault.id, proclamation: "Hear me") }
      )

      expect(message).to start_with("expected event :proclamation_read_event to match")
      expect(message).to include("Hear me")
    end
  end

  # An app's spec stubs a nested service with the builders and tests what the
  # caller does with the result.
  describe "response builders" do
    it "stubs a success the Herald then proclaims" do
      allow(inspect_vault).to receive(:call)
        .and_return(servus_success_response(vault_id: vault.id, gold_dragons: 1, maester_on_leave: false))

      expect(herald.call(vault_id: vault.id, proclamation: "Hear me")).to be_service_success
    end

    it "stubs a failure the Herald passes on, with the catalog's kind and message" do
      allow(inspect_vault).to receive(:call)
        .and_return(servus_failure_response(:"proving.tooling.purse_too_light", data: { held: 1, needed: 2 }))

      expect(herald.call(vault_id: vault.id, proclamation: "Hear me"))
        .to be_service_failure(:"proving.tooling.purse_too_light", kind: :unprocessable)
        .with_message("The purse holds 1 dragons, 2 are needed")
    end

    it "builds the same error the guard does" do
      built = servus_failure_response(:"proving.tooling.seal_broken", data: { vault_id: sealed.id })

      expect(built.error.to_h).to eq(inspect_vault.call(vault: sealed).error.to_h)
    end

    it "takes a message of its own" do
      built = servus_failure_response(:"proving.tooling.silent_refusal", message: "The Citadel says no")

      expect(built).to be_service_failure(kind: :forbidden).with_message("The Citadel says no")
    end

    it "uses the kind in words for a code with no message" do
      expect(servus_failure_response(:"proving.tooling.silent_refusal").error.message).to eq("Forbidden")
    end

    # The guide: "Nothing else is checked: not the data against the entry's
    # data schema". A stub can carry data the real service never could.
    it "does not check the data against the entry's data schema" do
      built = servus_failure_response(:"proving.tooling.seal_broken", data: { vault_id: "not an id" })

      expect(built.error.data).to eq(vault_id: "not an id")
    end

    it "refuses a code the catalog does not have" do
      expect { servus_failure_response(:"proving.tooling.unheard_of") }.to raise_error(Servus::Errors::UnknownCodeError)
      expect { servus_failure_response(:conflict) }.to raise_error(Servus::Errors::UnknownCodeError)
    end
  end
end
