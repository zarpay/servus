# frozen_string_literal: true

# =============================================================================
# ApplicationService — the abstract base every service inherits
# =============================================================================
#
# Features exercised:
#   - rescue_from with `use:` a catalog code
#   - rescue_from with several exception classes for one code
#   - rescue_from with a block, which passes `message:` and `data:`
#   - reason.cause
#
# ---------------------------------------------------------------------------
# Why have a base class at all?
# ---------------------------------------------------------------------------
#
# Services are composed, not subclassed: one concrete service should never
# inherit another. An abstract base is the exception. It carries what every
# service in the app shares, which here is how infrastructure exceptions
# become declines.
#
# A missing record or an invalid one is not a business outcome, but it should
# not escape as a raw exception either. Mapped once here, each becomes an
# ordinary decline Response with a code from the catalog.
class ApplicationService < Servus::Base
  # ---------------------------------------------------------------------------
  # Form one: name the code
  # ---------------------------------------------------------------------------
  #
  # The decline's kind and message come from the catalog entry. The exception
  # itself is kept on `result.reason.cause`, so nothing is lost for logging.
  rescue_from ActiveRecord::RecordNotFound, use: :record_not_found

  # ---------------------------------------------------------------------------
  # Form one again, for several exceptions
  # ---------------------------------------------------------------------------
  #
  # `use:` always names a code in the catalog, never a bare kind: every
  # decline a client can see is written down. upstream_timeout's kind is
  # `timeout`, which this app's catalog answers with a 504.
  #
  # One declaration takes any number of exception classes. A row lock that
  # never came is a timeout as much as a slow call is.
  rescue_from Timeout::Error, ActiveRecord::LockWaitTimeout, use: :upstream_timeout

  # ---------------------------------------------------------------------------
  # Form two: a block, when the decline needs more than a code
  # ---------------------------------------------------------------------------
  #
  # The block's value is the response. It sees only `complete` and `decline`,
  # not the service instance, which keeps it a translation step.
  #
  # `decline` takes here what it takes in a service. `message:` replaces the
  # catalog's "The record was invalid" with something specific, and `data:` is
  # checked against the entry's data schema like any other decline's.
  rescue_from ActiveRecord::RecordInvalid do |exception|
    messages = exception.record.errors.full_messages

    decline(:record_invalid, message: messages.to_sentence, data: { errors: messages })
  end
end
