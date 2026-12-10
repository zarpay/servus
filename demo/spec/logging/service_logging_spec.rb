# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Logging
# =============================================================================
#
# Features exercised:
#   - The call / success / failure log lines, a guard's failure included
#   - The lines for invalid arguments and for an uncaught exception
#   - A service writing through its own `logger`
#   - Servus.logger, config.logger, and a logger assigned to one class
#   - log_filter_parameters masking sensitive arguments
#   - The log line for a stream, written when a read ends
#   - Event emission logging via Bus.enable_logging!
#
# -----------------------------------------------------------------------------
# What Servus logs for free
# -----------------------------------------------------------------------------
#
# Every service call produces a line on the way in and a line on the way out,
# with a duration. Nothing in a service asks for this — it is part of the
# lifecycle that `.call` runs, which is one of the things lockdown exists to
# stop callers from skipping.
RSpec.describe "logging" do
  let(:house) { create(:house) }
  let(:from_vault) { create(:vault, house: house, gold_dragons: 1_000) }
  let(:to_vault) { create(:vault, gold_dragons: 0) }

  # Capture what Servus writes by swapping in a StringIO-backed logger.
  def captured_log
    io = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(io)
    yield
    io.string
  ensure
    Rails.logger = original
  end

  describe "a successful call" do
    subject(:log) do
      captured_log do
        Treasury::TransferGold::Service.call(
          from_vault_id: from_vault.id, to_vault_id: to_vault.id, gold_dragons: 10
        )
      end
    end

    it "logs the call with its arguments" do
      expect(log).to include("Calling Treasury::TransferGold::Service with args:")
      # Hash#inspect reads `gold_dragons: 10` from Ruby 3.4 and
      # `:gold_dragons=>10` before it.
      expect(log).to match(/gold_dragons(: |=>)10/)
    end

    # The queries the call ran, and their time, come from the same counters
    # as Rails' own "ActiveRecord: 1.2ms (5 queries)" request line.
    it "logs the outcome with a duration and the database work" do
      expect(log).to match(/Treasury::TransferGold::Service succeeded in [\d.]+ms \(\d+ queries, [\d.]+ms db\)/)
    end
  end

  describe "a guard failure" do
    subject(:log) do
      captured_log do
        Treasury::TransferGold::Service.call(
          from_vault_id: from_vault.id, to_vault_id: to_vault.id, gold_dragons: 99_999
        )
      end
    end

    # A guard's failure is an ordinary failure, and gets the failure line, at
    # warn, naming the code and the guard's message.
    it "logs the failure line, with the guard's code and message" do
      expect(log).to match(
        /Treasury::TransferGold::Service failed in [\d.]+ms \(\d+ quer(?:y|ies), [\d.]+ms db\) with error: treasury\.insufficient_gold: Vault holds 1000 dragons, needs 99999/
      )
      expect(log).not_to include("guard failed")
    end
  end

  describe "filtered arguments" do
    # config.log_filter_parameters reuses Rails' request-log filter list, so a
    # service argument matching one of those patterns is masked in the log
    # line — the same protection request logging already gives you.
    it "masks a sensitive argument rather than logging it" do
      secretive = stub_const("SecretiveService", Class.new(ApplicationService) do
        schema arguments: { type: "object", required: %w[token], properties: { token: { "type" => "string" } } }

        def initialize(token:) = @token = token
        def call = success(ok: true)
      end)

      log = captured_log { secretive.call(token: "hunter2") }

      expect(log).to include("[FILTERED]")
      expect(log).not_to include("hunter2")
    end

    # Worth knowing: the filter applies to service ARGUMENTS. Event payloads
    # go through a different path and are NOT filtered, so a secret put into a
    # payload will appear in the log.
    it "does not mask event payloads" do
      log = captured_log do
        RavenRequestedEvent.emit(house_id: house.id, message: "a token: hunter2")
      end

      expect(log).to include("hunter2")
    end
  end

  describe "a stream" do
    # The call is logged as a success as soon as the service returns, because
    # it has: the stream exists. The stream gets a line of its own when a read
    # of it ends, with how many values were written.
    let(:vault) { create(:vault) }
    let(:stream) { Ledger::StreamEntries::Service.call(vault: vault).data }

    before { create_list(:ledger_entry, 2, vault: vault) }

    it "logs how many values were streamed" do
      log = captured_log { stream.to_a }

      expect(log).to include("Ledger::StreamEntries::Service streamed 2 values")
    end

    it "logs nothing for a stream that is never read" do
      expect(captured_log { stream }).not_to include("streamed")
    end

    # A stream that fails part-way is a warning, with where it stopped.
    it "logs a stream that failed, and why" do
      log = captured_log { stream.each { vault.update!(sealed: true) } }

      expect(log).to match(/Ledger::StreamEntries::Service stream failed after 1 values with error: .*vault_sealed/)
    end
  end

  describe "event logging" do
    # Servus's log subscriber writes a line for every emission, with the
    # event's id, its name, how long the dispatch took, and the payload.
    it "logs each event with its timing" do
      log = captured_log { RavenRequestedEvent.emit(house_id: house.id, message: "Observed") }

      expect(log).to match(/Event :raven_requested_event \([\d.]+ms\)/)
    end
  end

  describe "a failure" do
    # The line reads `<code>: <message>`.
    it "logs the failure with a duration, as a warning" do
      log = captured_log { Citadel::ConsultRecords::Service.call(house_id: house.id, depth: "forbidden") }

      expect(log).to match(
        /Citadel::ConsultRecords::Service failed in [\d.]+ms \(\d+ quer(?:y|ies), [\d.]+ms db\) with error: citadel\.stacks_forbidden: The forbidden stacks are closed/
      )
    end
  end

  describe "invalid arguments" do
    it "logs the validation error before raising it" do
      log = captured_log do
        Citadel::ConsultRecords::Service.call(house_id: "one")
      rescue Servus::InvalidArgumentsError
        nil
      end

      expect(log).to include("Citadel::ConsultRecords::Service validation error: Invalid arguments")
    end
  end

  describe "an exception nothing rescues" do
    it "logs its class and message before raising it" do
      log = captured_log do
        Ledger::SealVault::Service.call(vault: nil, witnesses: [])
      rescue Servus::Extensions::Lazily::Errors::NotFoundError
        nil
      end

      expect(log).to include(
        "Ledger::SealVault::Service uncaught exception: " \
        "Servus::Extensions::Lazily::Errors::NotFoundError - Couldn't find Vault (vault was nil)"
      )
    end
  end

  describe "a service's own lines" do
    # `logger` inside a service is the logger Servus writes its lines through.
    it "go to the same place as the lines Servus writes" do
      log = captured_log { Citadel::AssessStanding::Service.call(house: house) }

      expect(log).to include("Assessing House #{house.name}")
      expect(log).to include("Citadel::AssessStanding::Service succeeded")
    end
  end

  describe "where the lines go" do
    let(:io) { StringIO.new }
    let(:other_logger) { ActiveSupport::Logger.new(io) }

    it "is Rails.logger unless something else is configured" do
      expect(Servus.logger).to be(Rails.logger)
      expect(Treasury::TransferGold::Service.logger).to be(Rails.logger)
    end

    describe "config.logger" do
      before { Servus.config.logger = other_logger }
      after { Servus.config.logger = nil }

      it "replaces Rails.logger for every service" do
        expect(Servus.logger).to be(other_logger)
        expect(Treasury::TransferGold::Service.logger).to be(other_logger)
      end

      it "receives the lines" do
        rails_log = captured_log { Citadel::CountRavens::Service.call(house: house) }

        expect(io.string).to include("Citadel::CountRavens::Service succeeded")
        expect(rails_log).not_to include("Citadel::CountRavens::Service")
      end
    end

    describe "a logger assigned to one service class" do
      before { Citadel::ArchiveService.logger = other_logger }
      after { Citadel::ArchiveService.logger = nil }

      it "is used by that class and its subclasses" do
        expect(Citadel::ArchiveService.logger).to be(other_logger)
        expect(Citadel::AssessStanding::Service.logger).to be(other_logger)
      end

      it "leaves every other service on the default" do
        expect(Citadel::ConsultRecords::Service.logger).to be(Rails.logger)
      end

      it "receives the lines Servus writes and the service's own" do
        Citadel::AssessStanding::Service.call(house: house)

        expect(io.string).to include("Calling Citadel::AssessStanding::Service", "Assessing House #{house.name}")
      end
    end
  end
end
