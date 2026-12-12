# frozen_string_literal: true

# =============================================================================
# Current — who is acting in this request
# =============================================================================
#
# ApiController sets the acting house from the X-House-Id header, after which
# config.default_context in config/initializers/servus.rb reads it. Every
# service an action calls, and every event those services emit, then carries
# the house as its actor.
class Current < ActiveSupport::CurrentAttributes
  attribute :house
end
