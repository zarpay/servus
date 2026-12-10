# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Streams
# =============================================================================
#
# Features exercised:
#   - `stream do |out|`: a success whose data is a Servus::Stream, run only
#     when read, and again on every read
#   - The `stream` schema, with `stream_validation` :all, :first and :off, set
#     on a service, inherited, and taken from `config.stream_validation`
#   - `failure` in the middle of a stream; its data checked against the catalog
#   - `error!`, a `rescue_from`'d exception and an undeclared one in a stream
#   - An exception raised by the code reading the stream
#
# Subject: Proving::Services::RollCall::Service (stream_validation :all).
RSpec.describe "Proving::Services: streams" do
  let(:roll_call) { Proving::Services::RollCall::Service }

  before do
    create(:house, name: "Stark")
    create(:house, :neutral, name: "Tully")
    create(:house, :rebellious, name: "Greyjoy")
  end

  def service(parent = ApplicationService, &body)
    stub_const("ProvingSpec::Stream#{SecureRandom.hex(4).upcase}", Class.new(parent, &body))
  end

  # A stream of { amount: } whose second value is a String, against a schema
  # that wants an integer.
  def careless(parent = ApplicationService, mode: nil)
    service(parent) do
      schema stream: { type: "object", required: %w[amount], properties: { amount: { "type" => "integer" } } }
      stream_validation mode if mode
      def call = stream { |out| out << { amount: 1 } << { amount: "two" } << { amount: 3 } }
    end
  end

  describe "a stream that reaches the end" do
    subject(:result) { roll_call.call }

    it "is a success whose data is a Servus::Stream" do
      expect(result).to be_service_success
      expect(result.data).to be_a(Servus::Stream)
    end

    it "yields every value, in order" do
      expect(result.data.to_a).to eq([
        { house: "Greyjoy", standing: "rebellious", swords: 0 },
        { house: "Stark", standing: "loyal", swords: 500 },
        { house: "Tully", standing: "neutral", swords: 100 }
      ])
    end

    it "has no error" do
      result.data.to_a

      expect(result.data.error).to be_nil
    end

    it "is Enumerable" do
      expect(result.data.map { |value| value[:house] }.first(2)).to eq(%w[Greyjoy Stark])
      expect(result.data.each).to be_a(Enumerator)
    end

    it "queries nothing until it is read" do
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }
      stream = ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { result.data }

      expect(queries).to eq(0)
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { stream.to_a }
      expect(queries).to be_positive
    end

    it "runs again on every read, seeing what changed in between" do
      stream = result.data
      first = stream.to_a
      create(:house, name: "Arryn")

      expect(stream.to_a.size).to eq(first.size + 1)
    end

    it "streams only the houses named" do
      expect(roll_call.call(houses: %w[Tully Stark]).data.map { |value| value[:house] }).to eq(%w[Stark Tully])
    end
  end

  describe "failure in the middle of a stream" do
    before { create(:house, :attainted, name: "Reyne") }

    let(:stream) { roll_call.call.data }

    it "is still a success when called: nothing has run yet" do
      expect(roll_call.call).to be_service_success
    end

    it "yields the values written before it, and stops" do
      expect(stream.to_a.map { |value| value[:house] }).to eq(%w[Greyjoy])
    end

    it "puts the failure on stream.error" do
      stream.to_a

      expect(stream.error).to be_a(Servus::Error)
      expect(stream.error.code).to eq(:"proving_services.roll_call.deserter")
      expect(stream.error.message).to eq("House Reyne did not answer the roll")
      expect(stream.error.data.house).to eq("Reyne")
    end

    it "raises nothing to the reader" do
      expect { stream.each { |_value| nil } }.not_to raise_error
    end

    it "clears the error on a read that reaches the end" do
      stream.to_a
      House.find_by!(name: "Reyne").update!(attainted: false)

      stream.to_a

      expect(stream.error).to be_nil
    end

    it "checks the failure's data against the catalog, raising to the reader" do
      klass = service { def call = stream { |out| out << 1; failure(:"proving_services.roll_call.deserter", data: { house: 1 }) } }

      expect { klass.call.data.to_a }.to raise_error(Servus::InvalidResultError, /proving_services.roll_call.deserter/)
    end
  end

  describe "exceptions in a stream" do
    it "error! raises Servus::Failure to the reader, after the values before it" do
      klass = service { def call = stream { |out| out << 1; error!(:"proving_services.tithe.crown_vault_sealed") } }
      read = []

      expect { klass.call.data.each { |value| read << value } }.to raise_error(Servus::Failure::Internal)
      expect(read).to eq([1])
    end

    it "one the service declares with rescue_from ends it with a failure, keeping the cause" do
      klass = service { def call = stream { |out| out << 1; House.find(0) } }
      stream = klass.call.data

      expect(stream.to_a).to eq([1])
      expect(stream.error.code).to eq(:record_not_found)
      expect(stream.error.cause).to be_a(ActiveRecord::RecordNotFound)
    end

    it "one a rescue_from block answers with a success is raised, as a stream cannot succeed early" do
      klass = service do
        rescue_from(KeyError) { |_exception| success(recovered: true) }
        def call = stream { |out| out << 1; {}.fetch(:raven) }
      end

      expect { klass.call.data.to_a }.to raise_error(KeyError)
    end

    it "one nothing declares is raised to the reader" do
      klass = service { def call = stream { |out| out << 1; raise IOError, "the raven died" } }

      expect { klass.call.data.to_a }.to raise_error(IOError, "the raven died")
    end

    it "one the reader raises reaches the reader, not the service's rescue_from" do
      klass = service do
        rescue_from StandardError, use: :upstream_timeout
        def call = stream { |out| out << 1 << 2 }
      end
      stream = klass.call.data

      expect { stream.each { |_value| raise KeyError, "the reader's own" } }.to raise_error(KeyError, "the reader's own")
      expect(stream.error).to be_nil
    end
  end

  describe "stream validation" do
    it "checks every value of RollCall, which sets :all" do
      broken = service(roll_call) do
        def call = stream { |out| out << { house: "Stark", standing: "loyal", swords: 1 } << { house: "Tully", standing: "sworn", swords: 1 } }
      end

      read = []
      expect { broken.call.data.each { |value| read << value } }.to raise_error(Servus::InvalidStreamError, %r{/standing})
      expect(read.size).to eq(1)
    end

    it "is inherited from the parent's stream_validation" do
      expect(service(roll_call).stream_validation_mode).to eq(:all)
    end

    it ":first checks only the first value" do
      expect(careless(mode: :first).call.data.to_a.size).to eq(3)
    end

    it ":first refuses a first value that is wrong" do
      klass = service do
        schema stream: { type: "integer" }
        stream_validation :first
        def call = stream { |out| out << "one" }
      end

      expect { klass.call.data.to_a }.to raise_error(Servus::InvalidStreamError)
    end

    it ":all checks every value" do
      expect { careless(mode: :all).call.data.to_a }.to raise_error(Servus::InvalidStreamError)
    end

    it ":off checks none" do
      expect(careless(mode: :off).call.data.to_a).to eq([{ amount: 1 }, { amount: "two" }, { amount: 3 }])
    end

    it "checks nothing for a service with no stream schema" do
      klass = service { def call = stream { |out| out << "anything" << 1 } }

      expect(klass.call.data.to_a).to eq(["anything", 1])
    end

    describe "config.stream_validation, for a service that sets none" do
      around do |example|
        before = Servus.config.stream_validation
        example.run
      ensure
        Servus.config.stream_validation = before
      end

      it "is :first in this app" do
        expect(Servus.config.stream_validation).to eq(:first)
        expect(careless.call.data.to_a.size).to eq(3)
      end

      it "checks every value when :all" do
        Servus.config.stream_validation = :all

        expect { careless.call.data.to_a }.to raise_error(Servus::InvalidStreamError)
      end

      it "checks none when :off" do
        Servus.config.stream_validation = :off
        klass = service do
          schema stream: { type: "integer" }
          def call = stream { |out| out << "one" }
        end

        expect(klass.call.data.to_a).to eq(["one"])
      end

      it "gives way to the service's own" do
        Servus.config.stream_validation = :off

        expect { careless(mode: :all).call.data.to_a }.to raise_error(Servus::InvalidStreamError)
      end

      it "refuses a mode it does not know, rather than checking nothing" do
        pending "gem bug: config.stream_validation takes any value, and one it does not know turns validation off"

        expect { Servus.config.stream_validation = :everything }.to raise_error(ArgumentError)
      end
    end

    it "refuses a stream_validation mode it does not know, rather than checking nothing" do
      pending "gem bug: stream_validation takes any value, and one it does not know turns validation off"

      expect { careless(mode: :every_value).call.data.to_a }.to raise_error(ArgumentError)
    end

    # A wrong value is a bug in the service. A `call` that returns a wrong
    # result raises, whatever its rescue_from declarations; a stream that
    # writes a wrong value should raise the same way.
    it "raises InvalidStreamError past a rescue_from StandardError" do
      pending "gem bug: a rescue_from that covers InvalidStreamError turns a wrong stream value into a failure on stream.error"

      klass = careless(mode: :all)
      klass.rescue_from StandardError, use: :upstream_timeout

      expect { klass.call.data.to_a }.to raise_error(Servus::InvalidStreamError)
    end
  end

  describe "a stream written inside a transaction" do
    let(:recorder) do
      service do
        def call
          stream do |out|
            ActiveRecord::Base.transaction(requires_new: true) do
              Raven.create!(house: House.first, message: "Roll called")
              out << :called
            end
          end
        end
      end
    end

    it "keeps what it wrote when the reader reads to the end" do
      expect { recorder.call.data.to_a }.to change(Raven, :count).by(1)
    end

    # The reader's exception leaves the service's block by `throw`, which
    # commits a transaction it passes through.
    it "rolls back what it wrote when the reader raises" do
      pending "gem bug: an exception raised by a stream's reader leaves the service's transaction by throw, which commits it"

      expect { recorder.call.data.each { |_value| raise IOError, "reader" } }.to raise_error(IOError)
      expect(Raven.count).to eq(0)
    end
  end
end
