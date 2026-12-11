# frozen_string_literal: true

module Treasury
  module TransferGold
    # =========================================================================
    # Treasury::TransferGold::Service — the flagship
    # =========================================================================
    #
    # Features exercised:
    #   - schema arguments: / result: with $ref into shared fragments
    #   - A custom guard beside `decline` in `call` and in private methods
    #   - decline from a helper, with checked data and a custom kind
    #   - emits on all three triggers, with block and `with:` payload builders
    #   - Conditional emission via if:
    #   - Multiple events on one trigger
    #   - The async block: the job's defaults, retries and discards
    #
    # -------------------------------------------------------------------------
    # What a service is for
    # -------------------------------------------------------------------------
    #
    # Everything below the guards is business logic and nothing else. There is
    # no argument checking, no nil handling, no "did they pass an integer" —
    # the arguments schema already rejected anything that would need it, before
    # `call` ran and before this object was even constructed.
    #
    # That is the trade Servus offers: declare the contract once, at the top,
    # and the body gets to assume it.
    #
    # -------------------------------------------------------------------------
    # A note on the schema
    # -------------------------------------------------------------------------
    #
    # Both amounts `$ref` the shared `core` fragment rather than restating
    # `{ type: 'integer', minimum: 0 }`. If the treasury ever moves to a
    # different representation, it changes in config/schemas/westeros.rb and
    # every service that refs it follows.
    #
    # `example:` values on the properties are not decoration — Servus's test
    # helpers read them, so `servus_arguments_example(self)` builds a valid
    # argument hash straight from this declaration. See
    # spec/matchers/servus_matchers_spec.rb.
    class Service < ApplicationService
      schema(
        arguments: {
          type: "object",
          required: %w[from_vault_id to_vault_id gold_dragons],
          properties: {
            from_vault_id: { "$ref" => "#/core/$defs/record_id" },
            to_vault_id: { "$ref" => "#/core/$defs/record_id", "example" => 2 },
            # Sibling keys override the fragment they resolve to: the shared
            # definition allows zero, but a transfer of nothing is meaningless,
            # so this site tightens it to 1 without touching the shared type.
            gold_dragons: {
              "$ref" => "#/core/$defs/gold_dragons",
              "minimum" => 1,
              "description" => "How many dragons to move"
            }
          }
        },
        result: {
          type: "object",
          required: %w[transferred from_balance to_balance],
          properties: {
            transferred: { "$ref" => "#/core/$defs/gold_dragons" },
            from_balance: { "$ref" => "#/core/$defs/gold_dragons" },
            to_balance: { "$ref" => "#/core/$defs/gold_dragons" }
          }
        }
      )

      # -----------------------------------------------------------------------
      # Event emission
      # -----------------------------------------------------------------------
      #
      # Three triggers, and more than one event on the complete trigger — a
      # trigger holds a list, and each entry gets its own payload.
      #
      # The default completed payload is `result.data`, which here happens to
      # match GoldTransferredEvent's schema exactly, so no builder is needed.
      # The other two need shaping, so they use a block and a `with:` method.
      emits :gold_transferred_event, on: :complete

      # A second event on the same trigger, with a payload built by a block.
      # The block is instance_exec'd, so it can call the service's own methods
      # as well as read `result`.
      emits :vault_audited_event, on: :complete do |result|
        { vault_id: from_vault.id, balance: result.data.from_balance }
      end

      # Conditional: only fires for transfers the Iron Bank would care about.
      # When the condition fails the event is skipped entirely — no payload is
      # built and nothing reaches the bus.
      emits :large_transfer_event, on: :complete,
            if: ->(result) { result.data.transferred >= 500 }

      # The decline trigger's default payload is `result.reason`, which is a
      # Servus::Reason rather than a Hash, so an event with an object payload
      # schema needs a builder. This one names a private method.
      emits :transfer_failed_event, on: :decline, with: :failure_payload

      # Fired by `error!` immediately before it raises. Note this never
      # coincides with :decline — an `error!` exits by exception, so the
      # normal after-call path that emits :decline never runs.
      emits :transfer_error_event, on: :error!, with: :failure_payload

      # -----------------------------------------------------------------------
      # Async configuration
      # -----------------------------------------------------------------------
      #
      # `async` configures the ActiveJob class Servus generates for this
      # service — here, Treasury::TransferGold::ServiceJob. Its block is
      # class_eval'd on the job, so it is ActiveJob's own surface: queue,
      # priority, retries, discards, callbacks. These are the defaults for
      # every call; `.set(...).call_async` changes them for one.
      async do
        queue_as :treasury
        queue_with_priority 5
        retry_on ActiveRecord::Deadlocked, wait: 5.seconds, attempts: 3
        discard_on ActiveJob::DeserializationError
      end

      def call
        # Preconditions first. Each ends the service with a decline if it does
        # not hold, whether it is a guard, a `decline` here or a `decline` in
        # a private method; none of them needs a `return`.
        refuse_rebellious_house!
        decline(:"treasury.vault_sealed") if from_vault.sealed?
        SufficientGoldGuard.enforce!(vault: from_vault, amount: gold_dragons)
        refuse_attainted_house!

        # Business logic only, from here down.
        ActiveRecord::Base.transaction do
          from_vault.withdraw!(gold_dragons)
          to_vault.deposit!(gold_dragons)
        end

        complete(
          transferred: gold_dragons,
          from_balance: from_vault.gold_dragons,
          to_balance: to_vault.gold_dragons
        )
      end

      private

      # `decline` ends the service wherever it is called, so a helper can use
      # it as well as `call`, and `call` need not check what it returns.
      def refuse_rebellious_house!
        house = from_vault.house
        return if %w[loyal neutral].include?(house.standing)

        decline(:"treasury.house_rebellious", data: { name: house.name })
      end

      # Its catalog entry has a data schema, so leaving out `name` raises, and
      # its kind is `attainted`, which this app's catalog answers with a 451.
      def refuse_attainted_house!
        house = from_vault.house

        decline(:"treasury.house_attainted", data: { name: house.name }) if house.attainted?
      end

      # Raises ActiveRecord::RecordNotFound for a bad id, which
      # ApplicationService's rescue_from turns into a :record_not_found
      # decline rather than letting it escape as an exception.
      def from_vault
        @from_vault ||= Vault.find(from_vault_id)
      end

      def to_vault
        @to_vault ||= Vault.find(to_vault_id)
      end

      # Shared by the :decline and :error! emissions. Both triggers hand a
      # Response whose `data` is nil and whose `reason` carries the detail, so
      # the payload has to be built from the reason rather than the data.
      def failure_payload(result)
        {
          from_vault_id: from_vault_id,
          reason: result.reason.code.to_s,
          detail: result.reason.message
        }
      end
    end
  end
end
