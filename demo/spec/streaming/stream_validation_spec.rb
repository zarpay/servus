# frozen_string_literal: true

require "rails_helper"

# =============================================================================
# Stream schemas and what a stream block may do
# =============================================================================
#
# Features exercised:
#   - A `stream` schema, and Servus::InvalidStreamError
#   - stream_validation :all, :first and :off
#   - config.stream_validation as the default for every service
#   - out.fail! with a code, with data, and with a kind
#   - An exception no rescue_from declares
#
# -----------------------------------------------------------------------------
# Why these services are written in the spec
# -----------------------------------------------------------------------------
#
# Ledger::StreamEntries::Service writes values that match its schema, which is
# the point of it. To see a schema refuse a value, something has to write a
# wrong one, so the services below exist only to misbehave.
#
# -----------------------------------------------------------------------------
# What is checked, and when
# -----------------------------------------------------------------------------
#
# A result schema is checked once, when the service returns. A stream has no
# such moment: its values arrive one at a time, after `call` has returned. So
# each value is checked as it is written, and a service chooses how many:
#
#   :first   the first value only. The default. Catches a wrong shape at
#            almost no cost.
#   :all     every value.
#   :off     none.
RSpec.describe "stream validation" do
  # Writes one good value, then one whose amount is a String.
  def careless_service(mode = nil)
    stub_const("StreamSpec::Careless", Class.new(ApplicationService) do
      schema(
        arguments: { type: "object" },
        stream: { type: "object", required: %w[amount], properties: { amount: { "type" => "integer" } } }
      )

      stream_validation mode if mode

      def call
        stream do |out|
          out << { amount: 1 }
          out << { amount: "two" }
        end
      end
    end)
  end

  describe "a value that breaks the schema" do
    # A wrong value is a bug in the service, not an outcome, so it raises as
    # an invalid result does. The values before it were already read.
    it "raises Servus::InvalidStreamError where it is written" do
      read = []

      expect { careless_service(:all).call.data.each { |value| read << value } }
        .to raise_error(Servus::InvalidStreamError, /Invalid stream value from StreamSpec::Careless/)
      expect(read).to eq([{ amount: 1 }])
    end

    it "is a Servus::ValidationError, like every other schema failure" do
      expect(Servus::InvalidStreamError).to be < Servus::ValidationError
    end
  end

  describe "stream_validation" do
    it ":all checks every value" do
      expect { careless_service(:all).call.data.to_a }.to raise_error(Servus::InvalidStreamError)
    end

    # The second value is wrong and nobody looks.
    it ":first checks only the first" do
      expect(careless_service(:first).call.data.to_a).to eq([{ amount: 1 }, { amount: "two" }])
    end

    it ":first still refuses a wrong first value" do
      service = stub_const("StreamSpec::WrongFromTheStart", Class.new(ApplicationService) do
        schema arguments: { type: "object" }, stream: { type: "integer" }
        stream_validation :first

        def call = stream { |out| out << "one" }
      end)

      expect { service.call.data.to_a }.to raise_error(Servus::InvalidStreamError)
    end

    it ":off checks nothing" do
      expect(careless_service(:off).call.data.to_a.size).to eq(2)
    end
  end

  describe "config.stream_validation" do
    around do |example|
      original = Servus.config.stream_validation
      example.run
    ensure
      Servus.config.stream_validation = original
    end

    # A service that does not choose takes the app's setting.
    it "is the default for a service that does not choose" do
      Servus.config.stream_validation = :all

      expect { careless_service.call.data.to_a }.to raise_error(Servus::InvalidStreamError)
    end

    it "is :first unless the app says otherwise" do
      expect(Servus.config.stream_validation).to eq(:first)
      expect(careless_service.call.data.to_a.size).to eq(2)
    end

    # The service's own choice wins.
    it "is overridden by a service's stream_validation" do
      Servus.config.stream_validation = :all

      expect(careless_service(:off).call.data.to_a.size).to eq(2)
    end
  end

  describe "out.fail!" do
    # `out.fail!` takes what `failure` takes. The service is under Ravens, so
    # :unreachable is ravens.unreachable, and the catalog entry both checks
    # the data and interpolates it into the message.
    let(:service) do
      stub_const("Ravens::StreamSightings", Class.new(ApplicationService) do
        schema arguments: { type: "object", properties: { ending: { "type" => "string" } } }

        def initialize(ending:) = @ending = ending

        def call
          stream do |out|
            out << "a raven over the Neck"

            case @ending
            when "code" then out.fail!(:unreachable, data: { destination: "the Wall" })
            when "kind" then out.fail!(kind: :timeout, message: "The rookery fell silent")
            when "bad_data" then out.fail!(:unreachable, data: {})
            end

            out << "never written"
          end
        end
      end)
    end

    def read(ending)
      service.call(ending: ending).data.tap(&:to_a)
    end

    it "ends the stream: nothing after it is written" do
      expect(service.call(ending: "code").data.to_a).to eq(["a raven over the Neck"])
    end

    it "fails with a catalog code, its data and its message" do
      error = read("code").error

      expect(error.code).to eq(:"ravens.unreachable")
      expect(error.data.destination).to eq("the Wall")
      expect(error.message).to eq("No raven can reach the Wall")
    end

    it "fails with a kind and a message of its own" do
      error = read("kind").error

      expect(error.kind).to eq(:timeout)
      expect(error.message).to eq("The rookery fell silent")
    end

    # The catalog entry's data schema is enforced here as it is for `failure`.
    it "checks the failure's data against the catalog entry" do
      expect { read("bad_data") }.to raise_error(Servus::InvalidResultError, /ravens.unreachable/)
    end
  end

  describe "an exception nothing declares" do
    # ApplicationService declares RecordNotFound and RecordInvalid. Anything
    # else raised while streaming is a bug, and reaches the reader as one.
    it "propagates to whoever is reading" do
      service = stub_const("StreamSpec::Broken", Class.new(ApplicationService) do
        schema arguments: { type: "object" }

        def call = stream { |_out| raise ArgumentError, "the ledger is ash" }
      end)

      expect { service.call.data.to_a }.to raise_error(ArgumentError, "the ledger is ash")
    end
  end
end
