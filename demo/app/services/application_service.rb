# frozen_string_literal: true

# =============================================================================
# ApplicationService — the abstract base every service inherits
# =============================================================================
#
# Features exercised:
#   - rescue_from with `use:` a catalog code
#   - rescue_from with a block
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
  # Form two: a block, when the failure needs more than a code
  # ---------------------------------------------------------------------------
  #
  # The block's value is the response. It sees only `success` and `failure`,
  # not the service instance, which keeps it a translation step.
  rescue_from ActiveRecord::RecordInvalid do |exception|
    failure(:record_invalid, message: exception.record.errors.full_messages.to_sentence)
  end
end
