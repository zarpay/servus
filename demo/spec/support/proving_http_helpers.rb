# frozen_string_literal: true

# =============================================================================
# Helpers for the Proving::Http request specs
# =============================================================================
#
# Included by the specs under spec/requests/proving_http only.
module ProvingHttpHelpers
  # The response body parsed as JSON.
  def json
    JSON.parse(response.body)
  end

  # Runs the block as production answers errors: Rails' public error pages
  # (or a small JSON body) rather than the debug page a local request gets.
  def with_public_exceptions
    key = "action_dispatch.show_detailed_exceptions"
    env = Rails.application.env_config
    had = env.key?(key)
    was = env[key]
    env[key] = false
    yield
  ensure
    had ? env[key] = was : env.delete(key)
  end

  # Runs the block with Rails letting exceptions out of the request, as
  # `show_exceptions = :none` does, so a spec can assert on the exception.
  def with_exceptions_raised
    key = "action_dispatch.show_exceptions"
    env = Rails.application.env_config
    was = env[key]
    env[key] = :none
    yield
  ensure
    env[key] = was
  end

  # The payloads of every `name` notification sent while the block ran.
  def notifications(name)
    payloads = []
    subscriber = ActiveSupport::Notifications.subscribe(name) { |event| payloads << event.payload }
    yield
    payloads
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end
end
