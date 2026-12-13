# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Log lines — the exact text and level of every line Servus writes
# =============================================================================
#
# Features exercised:
#   - The call line, the completed line and the declined line, word for word,
#     with the duration in milliseconds to one decimal
#   - The database note: "(1 query, ...)", "(N queries, ...)", and none for a
#     call that ran no queries
#   - The validation line for arguments, a result, a decline's data and an
#     event's payload; the exception line
#   - A rescue_from that turns an exception into a decline: no exception line
#   - The event line, and the stream lines
#   - The level of each line
#   - A record in the arguments, logged with inspect
#
# Every line is read from a real ActiveSupport::Logger that writes
# "LEVEL message" to a StringIO (spec/support/proving_tooling.rb).
RSpec.describe "Proving::Tooling log lines" do
  let(:inspect_vault) { Proving::Tooling::InspectVault::Service }
  let(:vault) { create(:vault, gold_dragons: 40) }

  # A number of milliseconds as the lines write it: one decimal place.
  def ms = /\d+\.\dms/

  describe "a completed call" do
    subject(:lines) { servus_log { inspect_vault.call(vault: vault.id, needed: 1) } }

    it "writes two lines, the call and the outcome, both at INFO" do
      expect(lines.size).to eq(2)
      expect(lines).to all(start_with("INFO "))
    end

    it "writes the call line with the arguments as given" do
      expect(lines.first).to eq("INFO Calling Proving::Tooling::InspectVault::Service with args: #{{ vault: vault.id, needed: 1 }.inspect}")
    end

    # Finding the vault is one query.
    it "writes the completed line in ms, with the one query, singular" do
      expect(lines.last).to match(/\AINFO Proving::Tooling::InspectVault::Service completed in #{ms} \(1 query, \d+\.\dms db\)\z/)
    end
  end

  describe "a call that runs no queries" do
    it "leaves the database note out" do
      lines = servus_log { inspect_vault.call(vault: vault, needed: 1) }

      expect(lines.last).to match(/\AINFO Proving::Tooling::InspectVault::Service completed in #{ms}\z/)
    end
  end

  describe "a call whose nested call runs the queries" do
    # Herald's line counts InspectVault's query, which ran inside it.
    it "counts them in both lines" do
      lines = servus_log { Proving::Tooling::Herald::Service.call(vault_id: vault.id, proclamation: "Winter is coming") }

      expect(lines).to include(match(/\AINFO Proving::Tooling::InspectVault::Service completed in #{ms} \(1 query, /))
      expect(lines).to include(match(/\AINFO Proving::Tooling::Herald::Service completed in #{ms} \(1 query, /))
    end

    it "logs the nested call's lines inside the outer call's" do
      lines = servus_log { Proving::Tooling::Herald::Service.call(vault_id: vault.id, proclamation: "Winter is coming") }
      services = lines.map { |line| line[/(Calling )?(Proving::Tooling::\w+::Service|Event)/, 2] }

      expect(services).to eq(%w[
        Proving::Tooling::Herald::Service
        Proving::Tooling::InspectVault::Service
        Proving::Tooling::InspectVault::Service
        Event
        Proving::Tooling::Herald::Service
      ])
    end
  end

  describe "a call that runs several queries" do
    it "says how many, plural" do
      service = Class.new(ApplicationService) do
        def call
          complete(count: Vault.count + House.count)
        end
      end
      stub_const("Proving::Tooling::Census", service)

      lines = servus_log { Proving::Tooling::Census.call }

      expect(lines.last).to match(/\AINFO Proving::Tooling::Census completed in #{ms} \(2 queries, \d+\.\dms db\)\z/)
    end

    # A stream's queries run when it is read, after its call has ended.
    it "counts none for a stream service whose block does the querying" do
      lines = servus_log { Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id]).data.to_a }

      expect(lines[1]).to match(/\AINFO Proving::Tooling::CountCoins::Service completed in #{ms}\z/)
    end
  end

  describe "a decline" do
    it "writes the decline line at WARN: code, then message" do
      lines = servus_log { inspect_vault.call(vault: vault, needed: 41) }

      expect(lines.last).to match(
        /\AWARN Proving::Tooling::InspectVault::Service declined in #{ms} with reason: proving\.tooling\.purse_too_light: The purse holds 40 dragons, 41 are needed\z/
      )
    end

    it "writes a guard's decline from a rescue_from block the same way, naming the exception, with no exception line" do
      sealed = create(:vault, :sealed)
      lines = servus_log { inspect_vault.call(vault: sealed, consult_citadel: true) }

      expect(lines.size).to eq(2)
      expect(lines.last).to start_with("WARN Proving::Tooling::InspectVault::Service declined in")
      expect(lines.last).to include("with reason: proving.tooling.seal_broken: The seal on vault #{sealed.id} is broken")
      expect(lines.last).to match(/ \(caused by Proving::Tooling::InspectVault::RavenLost: .+\)\z/)
      expect(lines.join).not_to include("uncaught exception")
    end

    it "writes the kind in words for a code with no message" do
      Proving::Tooling::MaestersLeaveGuard.archive_open = false
      service = Class.new(ApplicationService) { def call = Proving::Tooling::MaestersLeaveGuard.enforce! }
      stub_const("Proving::Tooling::LeaveService", service)

      lines = servus_log { Proving::Tooling::LeaveService.call }

      expect(lines.last).to end_with("with reason: proving.tooling.silent_refusal: Forbidden")
    ensure
      Proving::Tooling::MaestersLeaveGuard.archive_open = true
    end

    # rescue_from turned RecordNotFound into :record_not_found. The query
    # that found nothing is counted.
    it "writes a rescued exception as a decline, with its query" do
      lines = servus_log { inspect_vault.call(vault: 0) }

      expect(lines.last).to match(/\AWARN Proving::Tooling::InspectVault::Service declined in #{ms} \(1 query, \d+\.\dms db\) with reason: record_not_found: /)
    end
  end

  describe "a validation error" do
    it "writes the arguments' validation line at ERROR, and no outcome line" do
      lines = servus_log do
        expect { inspect_vault.call(vault: vault, needed: -1) }.to raise_error(Servus::InvalidArgumentsError)
      end

      expect(lines.size).to eq(2)
      expect(lines.last).to start_with("ERROR Proving::Tooling::InspectVault::Service validation error: Invalid arguments for Proving::Tooling::InspectVault::Service: ")
    end

    it "writes one for a guard's decline data that breaks the catalog's data schema" do
      stub_const("Proving::Tooling::RumourGuard", Class.new(Servus::Guard) {
        def verify = decline(:"proving.tooling.seal_broken", data: { vault_id: 1, rumour: "yes" })
      })
      stub_const("Proving::Tooling::RumourService", Class.new(ApplicationService) { def call = Proving::Tooling::RumourGuard.enforce! })

      lines = servus_log { expect { Proving::Tooling::RumourService.call }.to raise_error(Servus::InvalidResultError) }

      expect(lines.last).to start_with("ERROR Proving::Tooling::RumourService validation error: ")
      expect(lines.last).to include("proving.tooling.seal_broken")
    end

    it "writes one for an emitted event's payload" do
      service = Class.new(ApplicationService) do
        emits :proclamation_read_event, on: :complete
        def call = complete(vault_id: 1, proclamation: 7)
      end
      stub_const("Proving::Tooling::BadHerald", service)

      lines = servus_log { expect { Proving::Tooling::BadHerald.call }.to raise_error(Servus::InvalidEventError) }

      expect(lines.last).to start_with("ERROR Proving::Tooling::BadHerald validation error: Invalid payload for event :proclamation_read_event")
    end
  end

  describe "an uncaught exception" do
    it "writes the class and message at ERROR" do
      service = Class.new(ApplicationService) { def call = raise(KeyError, "no key to the vault") }
      stub_const("Proving::Tooling::Clumsy", service)

      lines = servus_log { expect { Proving::Tooling::Clumsy.call }.to raise_error(KeyError) }

      expect(lines.last).to eq("ERROR Proving::Tooling::Clumsy uncaught exception: KeyError - no key to the vault")
    end
  end

  describe "an event" do
    it "writes its id, name, duration and payload at INFO" do
      metadata = nil
      handler = ->(*, data) { metadata = data[:metadata] }

      lines = ActiveSupport::Notifications.subscribed(handler, "emit.servus") do
        servus_log { Proving::Tooling::ProclamationReadEvent.emit(vault_id: vault.id, proclamation: "Hear me") }
      end

      expect(lines).to eq(["INFO [#{metadata.id}] Event :proclamation_read_event (#{lines.first[/\((\d+\.\dms)\)/, 1]}) #{{ vault_id: vault.id, proclamation: 'Hear me' }.inspect}"])
      expect(lines.first).to match(/\(#{ms}\)/)
    end

    it "goes to Servus.logger, not the emitting service's own logger" do
      own = StringIO.new
      Proving::Tooling::Herald::Service.logger = ActiveSupport::Logger.new(own)

      lines = servus_log { Proving::Tooling::Herald::Service.call(vault_id: vault.id, proclamation: "Hear me") }

      expect(lines.grep(/Event :proclamation_read_event/).size).to eq(1)
      expect(own.string).not_to include("Event :")
      expect(own.string).to include("Calling Proving::Tooling::Herald::Service")
    ensure
      Proving::Tooling::Herald::Service.logger = nil
    end
  end

  describe "a stream" do
    let(:sealed) { create(:vault, :sealed) }

    it "writes how many values it sent, at INFO, when it is read" do
      lines = servus_log { Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id]).data.to_a }

      expect(lines.last).to eq("INFO Proving::Tooling::CountCoins::Service streamed 1 values")
    end

    it "writes the decline of a guard inside it at WARN, after the values before it" do
      lines = servus_log { Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id, sealed.id]).data.to_a }

      expect(lines.last).to eq(
        "WARN Proving::Tooling::CountCoins::Service stream declined after 1 values with reason: " \
        "proving.tooling.seal_broken: The seal on vault #{sealed.id} is broken"
      )
    end

    # The log subscriber skips the stream line when the reader raised,
    # saying "the call's own log line reports the exception". The call
    # ended before the stream was read, so nothing reports it: no line at
    # all is written for the read.
    it "writes nothing when the code reading it raises" do
      stream = Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id]).data

      lines = servus_log { expect { stream.each { raise IOError, "the client hung up" } }.to raise_error(IOError) }

      expect(lines).to be_empty
    end

    it "writes a line for each read" do
      stream = Proving::Tooling::CountCoins::Service.call(vault_ids: [vault.id]).data
      lines = servus_log { 2.times { stream.to_a } }

      expect(lines).to eq(["INFO Proving::Tooling::CountCoins::Service streamed 1 values"] * 2)
    end
  end

  describe "log level" do
    it "hides the INFO lines and keeps WARN and ERROR at :warn" do
      lines = servus_log(level: :warn) do
        inspect_vault.call(vault: vault, needed: 1)
        inspect_vault.call(vault: vault, needed: 100)
      end

      expect(lines.size).to eq(1)
      expect(lines.first).to start_with("WARN ")
    end
  end

  # Arguments are logged with inspect. Filtering hides secrets;
  # pass ids rather than records to keep the line short.
  describe "a record in the arguments" do
    it "is logged with inspect" do
      lines = servus_log { inspect_vault.call(vault: vault, needed: 1) }

      expect(lines.first).to include("#<Vault id: #{vault.id}")
    end
  end
end
