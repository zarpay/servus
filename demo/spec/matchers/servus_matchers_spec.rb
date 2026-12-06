# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Servus's RSpec matchers and example builders — every form
# =============================================================================
#
# Features exercised:
#   - be_service_success
#   - be_service_failure, by code, group and kind
#   - its chains: .with_message, .with_data and .from_guard
#   - have_schema for every kind of schema
#   - emit_event, with .with
#   - call_service, with .with and .async
#   - servus_arguments_example / servus_result_example / servus_failure_example
#   - servus_success_response / servus_failure_response
#
# raise_service_failure is for request specs: see spec/requests.
#
# -----------------------------------------------------------------------------
# Where they come from
# -----------------------------------------------------------------------------
#
# `require "servus/testing"` in rails_helper loads all of them. The matchers
# self-register on RSpec::Matchers, so they need no `config.include`. The
# example builders DO need including — see rails_helper.
RSpec.describe "Servus test helpers" do
  let(:house) { create(:house) }
  let(:from_vault) { create(:vault, house: house, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault, gold_dragons: 0) }

  def transfer(amount)
    Treasury::TransferGold::Service.call(
      from_vault_id: from_vault.id, to_vault_id: to_vault.id, gold_dragons: amount
    )
  end

  # A service with a `failure` schema, for the helpers that read one.
  let(:failing_service) do
    stub_const("MatcherSpec::Refuse", Class.new(Servus::Base) do
      schema(
        arguments: { type: "object" },
        failure: {
          type: "object",
          required: %w[available],
          properties: { available: { type: "integer", example: 10 } }
        }
      )

      def call = failure(:insufficient_gold, data: { available: 10 })
    end)
  end

  describe "be_service_success" do
    it "passes for a successful Response" do
      expect(transfer(10)).to be_service_success
    end

    it "fails for a failure" do
      expect(transfer(99_999)).not_to be_service_success
    end

    # A value that is not a Response is neither a success nor a failure, and
    # the message says what it was given.
    it "fails for anything that is not a Response" do
      expect(transferred: 10).not_to be_service_success

      matcher = be_service_success

      expect(matcher.matches?("done")).to be(false)
      expect(matcher.failure_message).to eq("expected a Servus::Response, got String")
    end
  end

  describe "be_service_failure" do
    def missing_vault
      Treasury::TransferGold::Service.call(
        from_vault_id: 999_999, to_vault_id: to_vault.id, gold_dragons: 1
      )
    end

    it "passes for any failure when given no arguments" do
      expect(transfer(99_999)).to be_service_failure
    end

    # Narrowed to a code, which is how you assert that the RIGHT failure
    # happened rather than just that something went wrong. The matcher asks
    # `error.matches?`, so everything below is also what `on.failure` accepts
    # in a controller.
    it "narrows to a code" do
      expect(missing_vault).to be_service_failure(:record_not_found)
    end

    it "does not match a different code" do
      expect(missing_vault).not_to be_service_failure(:record_invalid)
    end

    # A code can be written without its groups: :insufficient_gold matches
    # treasury.insufficient_gold.
    it "accepts a code without its groups" do
      expect(transfer(99_999)).to be_service_failure(:insufficient_gold)
      expect(transfer(99_999)).to be_service_failure(:"treasury.insufficient_gold")
    end

    # A group matches every code beneath it. Useful when the spec cares that
    # the treasury refused, not which rule refused.
    it "narrows to a group" do
      expect(transfer(99_999)).to be_service_failure(:treasury)
      expect(missing_vault).not_to be_service_failure(:treasury)
    end

    # A kind is the broadest match: any failure of that category, whatever
    # its code.
    it "narrows to a kind" do
      expect(missing_vault).to be_service_failure(:not_found)
      expect(transfer(99_999)).to be_service_failure(:unprocessable)
    end

    # `.with_message` is exact equality, not a substring match.
    it "chains an exact message" do
      create(:vault, house: house, sealed: true)
      result = Citadel::ConsultRecords::Service.call(house_id: house.id)

      expect(result)
        .to be_service_failure(:"citadel.vault_sealed")
        .with_message("The vault is sealed; records cannot be consulted")
    end

    # `.with_data` compares the failure's data, which lives on the error:
    # `result.data` is nil for a failed response. It takes RSpec matchers as
    # well as literal values.
    it "chains the failure's data" do
      attainted = create(:vault, house: create(:house, :attainted, name: "Reyne"), gold_dragons: 100)
      result = Treasury::TransferGold::Service.call(
        from_vault_id: attainted.id, to_vault_id: to_vault.id, gold_dragons: 1
      )

      expect(result).to be_service_failure(:house_attainted).with_data(name: "Reyne")
      expect(result).to be_service_failure(:attainted).with_data(hash_including(name: a_kind_of(String)))
      expect(result.data).to be_nil
    end
  end

  # There is no separate matcher for guards. A failed guard is an ordinary
  # failure whose error answers true to `guard?`, and `.from_guard` asserts
  # that.
  describe "be_service_failure with something that is not a Response" do
    it "fails and says what it was given" do
      expect(nil).not_to be_service_failure

      matcher = be_service_failure(:insufficient_gold)

      expect(matcher.matches?(:insufficient_gold)).to be(false)
      expect(matcher.failure_message).to eq("expected a Servus::Response, got Symbol")
    end
  end

  describe "be_service_failure.from_guard" do
    it "passes for any guard failure" do
      expect(transfer(99_999)).to be_service_failure.from_guard
    end

    # Narrowed by the code the guard declared with `error`.
    it "narrows to a guard's code" do
      expect(transfer(99_999)).to be_service_failure(:insufficient_gold).from_guard
    end

    it "does not match a different code" do
      expect(transfer(99_999)).not_to be_service_failure(:"servus.guards.state").from_guard
    end

    it "chains an exact message" do
      expect(transfer(99_999))
        .to be_service_failure(:insufficient_gold)
        .from_guard
        .with_message("Vault holds 1000 dragons, needs 99999")
    end

    # A guard failure IS a service failure, but the reverse is not true.
    it "does not pass for a failure that came from somewhere else" do
      not_found = Treasury::TransferGold::Service.call(
        from_vault_id: 999_999, to_vault_id: to_vault.id, gold_dragons: 1
      )

      expect(not_found).to be_service_failure
      expect(not_found).not_to be_service_failure.from_guard
    end
  end

  describe "have_schema" do
    it "checks each schema kind on a service" do
      expect(Treasury::TransferGold::Service).to have_schema(:arguments)
      expect(Treasury::TransferGold::Service).to have_schema(:result)
      expect(Ledger::StreamEntries::Service).to have_schema(:stream)
    end

    # No service in this app declares a `failure` schema: the shape of a
    # failure's data is declared per code, in the error catalog. A service
    # can still declare one, and it is checked as well as the catalog's.
    it "checks a failure schema where a service declares one" do
      expect(failing_service).to have_schema(:failure)
      expect(Treasury::TransferGold::Service).not_to have_schema(:failure)
    end

    it "checks the payload kind on an event" do
      expect(GoldTransferredEvent).to have_schema(:payload)
    end

    it "reports a kind that is not declared" do
      expect(Citadel::ConsultRecords::Service).not_to have_schema(:result)
    end

    it "says which class and kind, when negated and the schema is there" do
      matcher = have_schema(:payload)

      expect(matcher.matches?(DecreeUnheardEvent)).to be(true)
      expect(matcher.failure_message_when_negated)
        .to eq("expected DecreeUnheardEvent not to have a payload schema defined")
    end

    # A schema inherited from a base class counts.
    it "passes for an inherited schema" do
      expect(Ravens::BroadcastDecree::Service).to have_schema(:result)
    end

    # The matcher compiles the schema, so a broken $ref fails here rather than
    # at the first call in production. That makes it a useful CI guard.
    it "surfaces a broken ref rather than passing" do
      broken = stub_const("BrokenRefService", Class.new(Servus::Base) do
        schema arguments: { "$ref" => "#/nonexistent/$defs/thing" }
      end)

      expect { expect(broken).to have_schema(:arguments) }
        .to raise_error(Servus::Schema::UnknownKeyError)
    end
  end

  describe "emit_event" do
    it "passes when the event is emitted" do
      expect { transfer(10) }.to emit_event(:gold_transferred_event)
    end

    it "accepts an Event class as well as a symbol" do
      expect { transfer(10) }.to emit_event(GoldTransferredEvent)
    end

    it "chains a payload matcher" do
      expect { transfer(10) }
        .to emit_event(:gold_transferred_event)
        .with(hash_including(transferred: 10))
    end

    it "negates" do
      expect { transfer(10) }.not_to emit_event(:large_transfer_event)
    end
  end

  describe "call_service" do
    # Asserts that a service was invoked — and stubs it out in the process, so
    # the real service does not run.
    it "asserts a service was called" do
      expect { RavenRequestedEvent.handle(house_id: house.id, message: "x") }
        .to call_service(Ravens::DispatchMessage::Service).async
    end

    # A sharp edge worth knowing: `.with` on an async call must include the
    # SCHEDULING options too, not just the service's arguments. The enqueue
    # declaration adds `queue: :ravens`, and Servus passes it through to
    # call_async — so the actual call is the payload merged with the schedule.
    it "chains expected arguments, including the scheduling options" do
      expect { RavenRequestedEvent.handle(house_id: house.id, message: "x") }
        .to call_service(Ravens::DispatchMessage::Service)
        .async
        .with(house_id: house.id, message: "x", queue: :ravens)
    end

    # Without `.async` the matcher expects a synchronous `.call`. An Event
    # class never makes one, so the plain form is for direct
    # service-to-service calls.
    #
    # Note the outer service still returns its OWN Response. That matters: the
    # matcher stubs the inner service, so `Citadel::ConsultRecords::Service.call`
    # returns nil here. A service whose `call` returns nil rather than a
    # Response fails inside Servus, where the outcome is logged, with
    # `undefined method 'failure?' for nil` — an error that points at Servus
    # rather than at the service that forgot to return.
    it "expects a synchronous call without .async" do
      caller_service = stub_const("CallerService", Class.new(ApplicationService) do
        schema arguments: { type: "object" }

        def initialize(**) = nil

        def call
          Citadel::ConsultRecords::Service.call(house_id: 1)
          success(delegated: true)
        end
      end)

      expect { caller_service.call }.to call_service(Citadel::ConsultRecords::Service)
    end
  end

  describe "example builders" do
    # These read the `example:` keys out of a service's own schema, so a
    # fixture cannot drift from the contract — change the schema and the
    # fixture follows.
    it "builds arguments from the schema's examples" do
      args = servus_arguments_example(Treasury::TransferGold::Service)

      expect(args).to include(from_vault_id: 1, to_vault_id: 2, gold_dragons: 50)
    end

    it "accepts overrides" do
      args = servus_arguments_example(Treasury::TransferGold::Service, gold_dragons: 999)

      expect(args[:gold_dragons]).to eq(999)
      expect(args[:from_vault_id]).to eq(1)
    end

    # Useful for stubbing a collaborator: a Response shaped exactly like the
    # real thing, without running it.
    it "builds a success Response from the result schema" do
      result = servus_result_example(Treasury::TransferGold::Service)

      expect(result).to be_service_success
      expect(result.data.transferred).to eq(50)
    end

    # The example lands on `error.data`, where a failure's data lives.
    # Without `code:` the failure is of the kind :unprocessable; with it, a
    # short code is looked up from the service's namespace.
    it "builds a failure Response from the failure schema" do
      result = servus_failure_example(failing_service)

      expect(result).to be_service_failure(:unprocessable).with_data(available: 10)
      expect(result.data).to be_nil
    end

    it "names a catalog code and takes overrides" do
      result = servus_failure_example(failing_service, { available: 3 }, code: :"treasury.insufficient_gold")

      expect(result).to be_service_failure(:insufficient_gold).with_data(available: 3)
    end

    # Overrides may be keywords too. They are merged over the positional Hash.
    it "takes overrides as keywords" do
      result = servus_failure_example(failing_service, { available: 3 }, code: :"treasury.insufficient_gold",
                                                                         available: 4)

      expect(result).to be_service_failure(:insufficient_gold).with_data(available: 4)
    end

    # ---------------------------------------------------------------------------
    # Where an example can live in a schema
    # ---------------------------------------------------------------------------
    #
    # Ravens::BroadcastDecree and its base class use each form.
    describe "the forms of example they read" do
      let(:arguments) { servus_arguments_example(Ravens::BroadcastDecree::Service) }
      let(:result) { servus_result_example(Ravens::BroadcastDecree::Service).data }

      it "reads `example`" do
        expect(arguments[:urgent]).to be(false)
      end

      it "picks one of `examples`" do
        expect(arguments[:message]).to eq("The king is dead").or eq("Long live the king")
      end

      it "reads an example from the fragment a $ref points to" do
        expect(arguments).to include(house_id: 1, deliver_at: "2026-01-01T00:00:00Z")
      end

      it "keeps an example that is explicitly nil" do
        expect(result.to_h).to include(deliver_at: nil)
      end

      it "builds one item for an array of objects, from the items' own examples" do
        expect(result[:recipients]).to eq([{ id: 1, name: "Stark", standing: "loyal" }])
      end

      it "builds a nested object from its properties' examples" do
        expect(servus_result_example(Ledger::RecordEntry::Service).data[:entry])
          .to include(id: 1, direction: "debit", amount: 50)
      end

      it "leaves out a property that has no example" do
        expect(servus_arguments_example(Ledger::RecordEntry::Service)).not_to have_key(:vault)
      end

      it "merges overrides into nested examples" do
        args = servus_result_example(Ledger::RecordEntry::Service, entry: { amount: 75 }).data

        expect(args[:entry]).to include(direction: "debit", amount: 75)
      end

      it "produces arguments the service accepts" do
        issuer = create(:house)
        create(:house)

        expect(Ravens::BroadcastDecree::Service.call(**arguments, house_id: issuer.id)).to be_service_success
      end
    end

    # `from:` is the class whose namespace a short code is looked up in, as a
    # service's own `failure(:unreachable)` is.
    it "resolves a short code from a service's namespace with from:" do
      expect(servus_failure_response(:unreachable, data: { destination: "the Wall" },
                                                   from: Ravens::DispatchMessage::Service))
        .to be_service_failure(:"ravens.unreachable")
    end

    # `servus_failure_response` takes what `failure` takes: a code, or a kind
    # with a message. A bare String raises UnknownCodeError, as it does in a
    # service.
    it "builds bare responses without a schema" do
      expect(servus_success_response(id: 1)).to be_service_success

      expect(servus_failure_response(:"ravens.unreachable", data: { destination: "the Wall" }))
        .to be_service_failure(:unavailable)
        .with_message("No raven can reach the Wall")

      expect(servus_failure_response(kind: :not_found, message: "nope"))
        .to be_service_failure(:not_found)
        .with_message("nope")

      expect { servus_failure_response("nope") }.to raise_error(Servus::Errors::UnknownCodeError)
    end
  end
end
