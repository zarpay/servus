# frozen_string_literal: true

# =============================================================================
# ApiController — one answer for every decline nobody handled
# =============================================================================
#
# Features exercised:
#   - Servus::Error, raised by `call_service` for an unhandled decline
#   - error.status, the HTTP status of the reason's kind
#   - error.reason.to_h
#   - Current.house, which config.default_context turns into the actor
#
# `call_service` and the streaming helpers are mixed into every controller by
# the railtie. Nothing needs including.
#
# An action says what it renders for the outcomes it cares about. A decline it
# has no handler for is raised as a Servus::Error, and this is the one place
# that answers those. The status comes from the kind: a `not_found` is a 404,
# and this app's own `attainted` kind is the 451 its catalog gives it.
#
# Without this rescue_from the decline would still get the right status,
# because Rails is told the status of each kind. It would get Rails's error
# page rather than JSON.
#
# The acting house comes from the X-House-Id header. It is set in a
# before_action, and config.default_context runs after the before_action
# callbacks, so it sees it.
class ApiController < ActionController::API
  before_action { Current.house = House.find_by(id: request.headers["X-House-Id"]) }

  rescue_from Servus::Error do |error|
    render json: { reason: error.reason.to_h }, status: error.status
  end
end
