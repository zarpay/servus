# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Guards — every place a guard runs, proven through app code
# =============================================================================
#
# Features exercised:
#   - enforce! from `call`, from a private method, inside a `stream` block and
#     inside a `rescue_from` block
#   - enforce! outside a service: in a spec, in a controller with a
#     rescue_from, and in a controller without one (Rails' error page)
#   - passes?: true, false, ending nothing, and raising for bad arguments
#   - Argument schemas: required, defaults, types, unknown keys, nil
#   - Guard.new private
#   - A guard that takes a record or its id (SealIntactGuard)
#   - Failure data checked by the catalog entry's data schema
#   - Inheriting a guard
#   - Leaving a transaction with a guard's failure
#
# The app code is under app/guards/proving/tooling and
# app/services/proving/tooling.
RSpec.describe "Proving::Tooling guards", type: :request do
  include Servus::Testing::StreamHelpers

  let(:seal_guard)  { Proving::Tooling::SealIntactGuard }
  let(:purse_guard) { Proving::Tooling::PurseWeightGuard }
  let(:leave_guard) { Proving::Tooling::MaestersLeaveGuard }
  let(:inspect_vault) { Proving::Tooling::InspectVault::Service }

  let(:vault)        { create(:vault, gold_dragons: 40) }
  let(:sealed_vault) { create(:vault, :sealed, gold_dragons: 40) }

  # ---------------------------------------------------------------------------
  # Where enforce! can be called inside a service
  # ---------------------------------------------------------------------------
  describe "enforce! inside a service" do
    it "lets the service finish when every guard passes" do
      result = inspect_vault.call(vault: vault, needed: 40)

      expect(result).to be_service_success
      expect(result.data.to_h).to eq(vault_id: vault.id, gold_dragons: 40, maester_on_leave: true)
    end

    it "ends the service from call with the guard's failure" do
      result = inspect_vault.call(vault: sealed_vault)

      expect(result).to be_service_failure(:"proving.tooling.seal_broken", kind: :conflict)
        .with_message("The seal on vault #{sealed_vault.id} is broken")
        .with_data(vault_id: sealed_vault.id)
    end

    it "ends the service from a private method, filling the message from two keys" do
      result = inspect_vault.call(vault: vault, needed: 41)

      expect(result).to be_service_failure(:"proving.tooling.purse_too_light", kind: :unprocessable)
        .with_message("The purse holds 40 dragons, 41 are needed")
        .with_data(held: 40, needed: 41)
    end

    # The first guard that fails ends the service; the second never runs.
    it "stops at the first guard that fails" do
      allow(purse_guard).to receive(:enforce!).and_call_original

      result = inspect_vault.call(vault: create(:vault, :sealed, gold_dragons: 0), needed: 5)

      expect(result).to be_service_failure(:"proving.tooling.seal_broken")
      expect(purse_guard).not_to have_received(:enforce!)
    end

    # A guard's failure has no cause: it is not an exception.
    it "leaves cause nil for a failure from call" do
      expect(inspect_vault.call(vault: sealed_vault).error.cause).to be_nil
    end

    describe "from a rescue_from block" do
      # The block enforces SealIntactGuard on the id RavenLost carries. The
      # seal is broken, so the guard's failure is the response, and the
      # rescued exception is kept as its cause.
      it "makes the guard's failure the response, with the exception as its cause" do
        result = inspect_vault.call(vault: sealed_vault, consult_citadel: true)

        expect(result).to be_service_failure(:"proving.tooling.seal_broken").with_data(vault_id: sealed_vault.id)
        expect(result.error.cause).to be_a(Proving::Tooling::InspectVault::RavenLost)
        expect(result.error.cause.vault_id).to eq(sealed_vault.id)
      end

      # When the guard passes, the block carries on to its own failure.
      it "carries on past a guard that passes" do
        result = inspect_vault.call(vault: vault, consult_citadel: true)

        expect(result).to be_service_failure(:"proving.tooling.raven_lost", kind: :unavailable)
        expect(result.error.cause).to be_a(Proving::Tooling::InspectVault::RavenLost)
      end

      it "is an ordinary failure to whoever called, with the kind's status" do
        failure = Servus::Failure.for(inspect_vault.call(vault: sealed_vault, consult_citadel: true))

        expect(failure).to be_a(Servus::Failure::Conflict)
        expect(failure.status).to eq(409)
      end
    end

    describe "inside a stream block" do
      let!(:first)  { create(:vault, gold_dragons: 1) }
      let!(:second) { create(:vault, :sealed, gold_dragons: 2) }
      let!(:third)  { create(:vault, gold_dragons: 3) }

      let(:stream) { Proving::Tooling::CountCoins::Service.call(vault_ids: [first.id, second.id, third.id]).data }

      # The call succeeds: the block has not run yet.
      it "does not run the guard until the stream is read" do
        allow(seal_guard).to receive(:enforce!).and_call_original

        expect(Proving::Tooling::CountCoins::Service.call(vault_ids: [second.id])).to be_service_success
        expect(seal_guard).not_to have_received(:enforce!)
      end

      it "ends the stream at the sealed vault, keeping what was written before it" do
        expect(stream.to_a).to eq([{ vault_id: first.id, gold_dragons: 1 }])
      end

      it "leaves the guard's failure on stream.error" do
        stream.to_a

        expect(stream.error).to be_a(Servus::Error)
        expect(stream.error.code).to eq(:"proving.tooling.seal_broken")
        expect(stream.error.data).to eq(vault_id: second.id)
      end

      it "has no error when every vault is unsealed" do
        open_stream = Proving::Tooling::CountCoins::Service.call(vault_ids: [first.id, third.id]).data

        expect(open_stream.to_a.size).to eq(2)
        expect(open_stream.error).to be_nil
      end

      # Through a real route: the values before the guard, then an `error`
      # event with the guard's failure.
      it "ends a server-sent event stream with an error event" do
        get "/proving/tooling/vaults/coins", params: { vault_ids: [first.id, second.id, third.id] }

        events = sse_events(response)
        expect(events.map(&:event)).to eq(%w[count error])
        expect(events.last.data).to include("code" => "proving.tooling.seal_broken", "kind" => "conflict")
      end
    end

    # The guide says leaving a transaction with `throw` commits it. A
    # guard's failure is a throw.
    describe "leaving a transaction" do
      let(:withdrawing_service) do
        Class.new(ApplicationService) do
          schema arguments: {
            type: "object", required: %w[vault_id],
            properties: { vault_id: { "type" => "integer" } }
          }

          def call
            vault = Vault.find(vault_id)
            Vault.transaction(requires_new: true) do
              vault.withdraw!(10)
              Proving::Tooling::SealIntactGuard.enforce!(vault: vault)
            end
            success(nil)
          end
        end
      end

      before { stub_const("Proving::Tooling::WithdrawThenCheck", withdrawing_service) }

      it "commits what the block wrote before the guard failed" do
        result = Proving::Tooling::WithdrawThenCheck.call(vault_id: sealed_vault.id)

        expect(result).to be_service_failure(:"proving.tooling.seal_broken")
        expect(sealed_vault.reload.gold_dragons).to eq(30)
      end
    end

    # rescue_from covers what `call` raises, and a guard's bad arguments are
    # raised in `call`. A service that rescues StandardError turns a caller
    # bug into a failure; one that does not lets it through.
    describe "with arguments its schema refuses" do
      def service_rescuing(*exceptions)
        Class.new(ApplicationService) do
          rescue_from(*exceptions, use: :"proving.tooling.raven_lost") if exceptions.any?

          def call
            Proving::Tooling::PurseWeightGuard.enforce!(held: "a heavy purse")
            success(nil)
          end
        end
      end

      it "raises Servus::InvalidArgumentsError out of the service" do
        stub_const("Proving::Tooling::CarelessService", service_rescuing)

        expect { Proving::Tooling::CarelessService.call }
          .to raise_error(Servus::InvalidArgumentsError, /Invalid arguments for Proving::Tooling::PurseWeightGuard/)
      end

      # Servus's own exceptions are never rescued, even when declared.
      it "is raised past a rescue_from that names it" do
        stub_const("Proving::Tooling::ForgivingService", service_rescuing(Servus::ValidationError))

        expect { Proving::Tooling::ForgivingService.call }.to raise_error(Servus::InvalidArgumentsError)
      end
    end
  end

  # ---------------------------------------------------------------------------
  # enforce! outside a service
  # ---------------------------------------------------------------------------
  describe "enforce! outside a service" do
    it "returns nil when the guard passes" do
      expect(seal_guard.enforce!(vault: vault)).to be_nil
    end

    it "raises the Servus::Failure subclass of the guard's kind" do
      expect { seal_guard.enforce!(vault: sealed_vault) }.to raise_error(Servus::Failure::Conflict) { |failure|
        expect(failure.status).to eq(409)
        expect(failure.message).to eq("proving.tooling.seal_broken: The seal on vault #{sealed_vault.id} is broken")
        expect(failure.response).to be_service_failure(:"proving.tooling.seal_broken").with_data(vault_id: sealed_vault.id)
      }
    end

    it "is matched by raise_service_failure, by code, group and kind" do
      expect { purse_guard.enforce!(held: 0) }.to raise_service_failure(:"proving.tooling.purse_too_light")
      expect { purse_guard.enforce!(held: 0) }.to raise_service_failure(:"proving.tooling")
      expect { purse_guard.enforce!(held: 0) }.to raise_service_failure(kind: :unprocessable)
      expect { purse_guard.enforce!(held: 1) }.not_to raise_service_failure
    end

    # A `throw` that no service catches would be an UncaughtThrowError. A
    # catch for a different tag must not make enforce! think it is inside a
    # service.
    it "still raises inside an unrelated catch block" do
      expect { catch(:somewhere_else) { seal_guard.enforce!(vault: sealed_vault) } }
        .to raise_error(Servus::Failure::Conflict)
    end

    describe "in a controller" do
      it "is rendered by the controller's rescue_from Servus::Failure with the kind's status" do
        get "/proving/tooling/vaults/#{sealed_vault.id}/seal"

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body["error"]).to include("code" => "proving.tooling.seal_broken", "kind" => "conflict")
      end

      it "renders nothing special when the guard passes" do
        get "/proving/tooling/vaults/#{vault.id}/seal"

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to eq("sealed" => false)
      end

      # No rescue_from in SealsController: Rails' own exception handling
      # answers, with the status the railtie registered for the kind.
      it "gets the kind's status from Rails when nothing rescues it" do
        get "/proving/tooling/seals/#{sealed_vault.id}"

        expect(response).to have_http_status(:conflict)
      end

      it "answers 204 from the same action when the guard passes" do
        get "/proving/tooling/seals/#{vault.id}"

        expect(response).to have_http_status(:no_content)
      end

      it "is answered 404 by the controller's handler for a missing vault" do
        get "/proving/tooling/vaults/0/seal"

        expect(response).to have_http_status(:not_found)
      end
    end

    describe "through call_service in a controller" do
      it "renders the success" do
        get "/proving/tooling/vaults/#{vault.id}", params: { needed: 10 }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body).to include("vault_id" => vault.id, "gold_dragons" => 40)
      end

      it "handles every code of the group with one on.failure" do
        get "/proving/tooling/vaults/#{vault.id}", params: { needed: 100 }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body.dig("error", "code")).to eq("proving.tooling.purse_too_light")

        get "/proving/tooling/vaults/#{sealed_vault.id}"

        expect(response).to have_http_status(:conflict)
        expect(response.parsed_body.dig("error", "code")).to eq("proving.tooling.seal_broken")
      end

      it "raises a failure the action has no handler for, rendered by ApiController" do
        get "/proving/tooling/vaults/0"

        expect(response).to have_http_status(:not_found)
        expect(response.parsed_body.dig("error", "code")).to eq("record_not_found")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # passes?
  # ---------------------------------------------------------------------------
  describe "passes?" do
    it "is true when the guard passes and false when it does not" do
      expect(seal_guard.passes?(vault: vault)).to be(true)
      expect(seal_guard.passes?(vault: sealed_vault)).to be(false)
    end

    it "ends nothing inside a service" do
      leave_guard.archive_open = false

      result = inspect_vault.call(vault: vault)

      expect(result).to be_service_success
      expect(result.data.maester_on_leave).to be(false)
    ensure
      leave_guard.archive_open = true
    end

    it "raises for arguments the schema refuses, rather than answering false" do
      expect { purse_guard.passes?(held: nil) }.to raise_error(Servus::InvalidArgumentsError)
      expect { purse_guard.passes?(held: "40") }.to raise_error(Servus::InvalidArgumentsError)
      expect { purse_guard.passes?(held: 1, needed: -1) }.to raise_error(Servus::InvalidArgumentsError)
    end

    it "raises ArgumentError for an argument the schema does not list" do
      expect { purse_guard.passes?(held: 1, purse: "silk") }.to raise_error(ArgumentError, "unknown keyword: :purse")
    end

    it "raises for a guard with no arguments schema given an argument" do
      expect { leave_guard.passes?(maester: "Pycelle") }.to raise_error(ArgumentError, "unknown keyword: :maester")
    end
  end

  # ---------------------------------------------------------------------------
  # Argument schemas
  # ---------------------------------------------------------------------------
  describe "arguments" do
    it "applies a schema default for an argument left out" do
      expect(purse_guard.passes?(held: 1)).to be(true)
      expect(purse_guard.passes?(held: 0)).to be(false)
    end

    it "uses the argument given over the default" do
      expect(purse_guard.passes?(held: 1, needed: 0)).to be(true)
      expect { purse_guard.enforce!(held: 0, needed: 0) }.not_to raise_error
    end

    it "raises Servus::InvalidArgumentsError for a missing required argument, naming the guard" do
      expect { purse_guard.enforce!(needed: 1) }
        .to raise_error(Servus::InvalidArgumentsError, /Invalid arguments for Proving::Tooling::PurseWeightGuard/)
    end

    it "raises a Servus::ValidationError, so a rescue of the base class catches it" do
      expect { seal_guard.enforce!(vault: nil) }.to raise_error(Servus::ValidationError)
    end

    # Readers are written the first time the guard runs.
    it "keeps every reader private" do
      purse_guard.passes?(held: 1, needed: 1)

      expect(purse_guard.private_instance_methods(false)).to include(:held, :needed)
    end

    it "keeps Guard.new private" do
      expect { purse_guard.new(held: 1) }.to raise_error(NoMethodError, /private method .new./)
      expect { leave_guard.new }.to raise_error(NoMethodError)
    end

    it "keeps failure private" do
      expect(purse_guard.private_method_defined?(:failure)).to be(true)
    end
  end

  # ---------------------------------------------------------------------------
  # A guard that takes a record or its id
  # ---------------------------------------------------------------------------
  describe "a record or its id" do
    it "takes the record" do
      expect(seal_guard.passes?(vault: sealed_vault)).to be(false)
    end

    it "takes the id, and finds the record" do
      expect(seal_guard.passes?(vault: sealed_vault.id)).to be(false)
      expect(seal_guard.passes?(vault: vault.id)).to be(true)
    end

    it "does not query when given the record" do
      record = Vault.find(vault.id)

      queries = []
      callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { seal_guard.passes?(vault: record) }

      expect(queries).to be_empty
    end

    it "raises ActiveRecord::RecordNotFound for an id with no vault, outside a service" do
      expect { seal_guard.passes?(vault: 0) }.to raise_error(ActiveRecord::RecordNotFound)
    end

    it "is a :record_not_found failure inside a service, through rescue_from" do
      expect(inspect_vault.call(vault: 0)).to be_service_failure(:record_not_found, kind: :not_found)
    end

    it "refuses a value that is neither a record nor an id" do
      expect { seal_guard.passes?(vault: "the Eyrie") }.to raise_error(Servus::InvalidArgumentsError)
    end

    # Servus writes a reader for each argument only when the guard has none.
    it "keeps the guard's own reader rather than writing one" do
      seal_guard.passes?(vault: vault)

      expect(seal_guard.instance_method(:vault).source_location.first).to end_with("app/guards/proving/tooling/seal_intact_guard.rb")
    end
  end

  # ---------------------------------------------------------------------------
  # Failure data and the catalog's data schema
  # ---------------------------------------------------------------------------
  describe "failure data checked against the catalog entry's data schema" do
    # seal_broken's data schema forbids any key but vault_id.
    let(:chatty_guard) do
      Class.new(Servus::Guard) do
        schema arguments: { type: "object", properties: { vault_id: { "type" => "integer" } } }

        def verify
          failure(:"proving.tooling.seal_broken", data: { vault_id: vault_id, rumour: "Littlefinger" })
        end
      end
    end

    let(:service_using_it) do
      Class.new(ApplicationService) do
        def call
          Proving::Tooling::ChattyGuard.enforce!(vault_id: 1)
        end
      end
    end

    before do
      stub_const("Proving::Tooling::ChattyGuard", chatty_guard)
      stub_const("Proving::Tooling::ChattyService", service_using_it)
    end

    it "raises Servus::InvalidResultError when a service returns the guard's failure" do
      expect { Proving::Tooling::ChattyService.call }
        .to raise_error(Servus::InvalidResultError, /proving\.tooling\.seal_broken/)
    end

    it "raises Servus::InvalidResultError for data of the wrong type" do
      stub_const("Proving::Tooling::WrongTypeGuard", Class.new(Servus::Guard) {
        def verify = failure(:"proving.tooling.seal_broken", data: { vault_id: "one" })
      })
      service = Class.new(ApplicationService) { def call = Proving::Tooling::WrongTypeGuard.enforce! }
      stub_const("Proving::Tooling::WrongTypeService", service)

      expect { Proving::Tooling::WrongTypeService.call }.to raise_error(Servus::InvalidResultError)
    end

    it "raises Servus::InvalidResultError when a guard leaves out required data" do
      stub_const("Proving::Tooling::SilentGuard", Class.new(Servus::Guard) {
        def verify = failure(:"proving.tooling.purse_too_light")
      })
      service = Class.new(ApplicationService) { def call = Proving::Tooling::SilentGuard.enforce! }
      stub_const("Proving::Tooling::SilentService", service)

      expect { Proving::Tooling::SilentService.call }.to raise_error(Servus::InvalidResultError)
    end

    it "raises Servus::InvalidResultError when the guard fails inside a stream" do
      service = Class.new(ApplicationService) do
        def call
          stream { |_out| Proving::Tooling::ChattyGuard.enforce!(vault_id: 1) }
        end
      end
      stub_const("Proving::Tooling::ChattyStream", service)

      expect { Proving::Tooling::ChattyStream.call.data.to_a }.to raise_error(Servus::InvalidResultError)
    end

    # Outside a service no response is validated, so nothing checks the
    # data: enforce! raises the Failure with the data as the guard gave it,
    # and passes? answers false. The guide says the data is checked "when the
    # service's response is validated", which is consistent with this.
    it "is not checked outside a service" do
      expect { Proving::Tooling::ChattyGuard.enforce!(vault_id: 1) }.to raise_error(Servus::Failure::Conflict) { |failure|
        expect(failure.error.data).to eq(vault_id: 1, rumour: "Littlefinger")
      }
      expect(Proving::Tooling::ChattyGuard.passes?(vault_id: 1)).to be(false)
    end

    # The failure schema of InspectVault lists the guards' codes. A guard
    # whose code is not on it is refused.
    it "raises Servus::InvalidResultError for a guard's code the service's failure schema does not list" do
      service = Class.new(ApplicationService) do
        schema failure: { type: "object", properties: { code: { "enum" => %w[proving.tooling.seal_broken] } } }

        def call = Proving::Tooling::PurseWeightGuard.enforce!(held: 0)
      end
      stub_const("Proving::Tooling::NarrowService", service)

      expect { Proving::Tooling::NarrowService.call }
        .to raise_error(Servus::InvalidResultError, /Invalid failure proving\.tooling\.purse_too_light/)
    end
  end

  # ---------------------------------------------------------------------------
  # Messages
  # ---------------------------------------------------------------------------
  describe "messages" do
    it "is the kind in words for a code with no message anywhere" do
      leave_guard.archive_open = false

      expect { leave_guard.enforce! }.to raise_error(Servus::Failure::Forbidden) { |failure|
        expect(failure.error.message).to eq("Forbidden")
      }
    ensure
      leave_guard.archive_open = true
    end
  end

  # ---------------------------------------------------------------------------
  # Inheritance
  # ---------------------------------------------------------------------------
  describe "a guard that inherits another" do
    let(:strict_purse) do
      Class.new(Proving::Tooling::PurseWeightGuard) do
        def verify
          failure(:"proving.tooling.purse_too_light", data: { held: held, needed: needed * 2 }) if held < needed * 2
        end
      end
    end

    before { stub_const("Proving::Tooling::StrictPurseGuard", strict_purse) }

    it "inherits the arguments schema, its default and its readers" do
      expect(Proving::Tooling::StrictPurseGuard.passes?(held: 2)).to be(true)
      expect(Proving::Tooling::StrictPurseGuard.passes?(held: 1)).to be(false)
      expect { Proving::Tooling::StrictPurseGuard.passes?(held: "x") }.to raise_error(Servus::InvalidArgumentsError)
    end

    it "leaves the parent guard as it was" do
      expect(purse_guard.passes?(held: 1)).to be(true)
    end
  end
end
