# frozen_string_literal: true

# =============================================================================
# ApplicationService — the abstract base every service inherits
# =============================================================================
#
# Features exercised:
#   - rescue_from with `use:` a catalog code
#   - rescue_from with `use:` a kind
#   - rescue_from with a block, which passes `message:` and `data:`
#   - error.cause
#
# ---------------------------------------------------------------------------
# Why have a base class at all?
# ---------------------------------------------------------------------------
#
# Services are composed, not subclassed: one concrete service should never
# inherit another. An abstract base is the exception. It carries what every
# service in the app shares, which here is how infrastructure exceptions
# become failures.
#
# A missing record or an invalid one is not a business outcome, but it should
# not escape as a raw exception either. Mapped once here, each becomes an
# ordinary failure Response with a code from the catalog.
class ApplicationService < Servus::Base
  # ---------------------------------------------------------------------------
  # Form one: name the code
  # ---------------------------------------------------------------------------
  #
  # The failure's kind and message come from the catalog entry. The exception
  # itself is kept on `result.error.cause`, so nothing is lost for logging.
  rescue_from ActiveRecord::RecordNotFound, use: :record_not_found

  # ---------------------------------------------------------------------------
  # Form one again: name a kind
  # ---------------------------------------------------------------------------
  #
  # A kind is enough when no client needs to tell this failure from any other
  # of its kind. The failure's code is then the kind itself, and its message
  # is the kind in words: "Timeout". This app's catalog changes the status of
  # `timeout` to 504.
  #
  # Under `config.error_catalog = :strict` this would raise, because strict
  # mode wants a catalogued code for every failure.
  #
  # One declaration takes any number of exception classes. A row lock that
  # never came is a timeout as much as a slow call is.
  rescue_from Timeout::Error, ActiveRecord::LockWaitTimeout, use: :timeout

  # ---------------------------------------------------------------------------
  # Form two: a block, when the failure needs more than a code
  # ---------------------------------------------------------------------------
  #
  # The block's value is the response. It sees only `success` and `failure`,
  # not the service instance, which keeps it a translation step.
  #
  # `failure` takes here what it takes in a service. `message:` replaces the
  # catalog's "The record was invalid" with something specific, and `data:` is
  # checked against the entry's data schema like any other failure's.
  rescue_from ActiveRecord::RecordInvalid do |exception|
    messages = exception.record.errors.full_messages

    failure(:record_invalid, message: messages.to_sentence, data: { errors: messages })
  end
end
