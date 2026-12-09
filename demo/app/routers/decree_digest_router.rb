# frozen_string_literal: true

# =============================================================================
# DecreeDigestRouter — a router that schedules its reaction
# =============================================================================
#
# Features exercised:
#   - Servus::Events::Invocation options: wait_until: and job_options:
#
# -----------------------------------------------------------------------------
# Why a router and not `enqueue`
# -----------------------------------------------------------------------------
#
# The options of an `enqueue` declaration are read once, when the Event class
# loads, so `wait_until:` there would name one moment for the life of the
# process. A router builds its invocations when the event is emitted, which is
# where a time such as "the end of today" belongs.
class DecreeDigestRouter < Servus::Events::Router
  def resolve(event_name, payload)
    return [] unless event_name == :decree_broadcast_event

    [
      Servus::Events::Invocation.new(
        service: Ravens::DispatchMessage::Service,
        params: { house_id: payload[:issued_by], message: "Today's decree left for #{payload[:ravens_sent]} houses" },
        options: { wait_until: Time.current.end_of_day, job_options: { priority: 20 } }
      )
    ]
  end
end
