# frozen_string_literal: true

class TrackingService < Servus::Base
  class << self
    def calls
      @calls ||= []
    end

    def last_call
      calls.last
    end

    def reset!
      @calls = []
    end
  end

  schema arguments: {
    type: 'object',
    properties: {
      user_id: { type: 'integer' }
    }
  }

  def call
    self.class.calls << { user_id: user_id }
    complete(user_id: user_id)
  end
end

class ServiceA < TrackingService; end
class ServiceB < TrackingService; end

class UserCreatedEvent < Servus::Event
  event_name :user_created

  enqueue ServiceA
end

# --- Async extension fixtures ------------------------------------------------
#
# Real, top-level service constants so the async extension generates stable,
# uniquely-named job classes (e.g. AsyncEmailService -> AsyncEmailServiceJob)
# that persist for the whole suite — no per-example constant juggling. Each
# `.async(...)` fixture is dedicated to a single example so configuring its job
# class can't leak into others.
#
# The schema lists every argument the async specs pass to these services.
class AsyncFixtureService < Servus::Base
  schema arguments: {
    type: 'object',
    properties: {
      foo: { type: 'string' },
      bar: { type: 'string' },
      queue: { type: 'string' },
      test: { type: 'string' },
      to: { type: 'string' },
      token: { type: 'string' },
      note: { type: 'string' },
      user_id: { type: 'integer' }
    }
  }

  def call
    complete(to: to, user_id: user_id)
  end
end

# Each fixture below is dedicated to a single concern so configuring its
# generated job class (queue, priority, retries) can't leak between examples:
# AsyncEmailService drives call_async + job perform; AsyncQueueService,
# AsyncPriorityService, AsyncBlockService and AsyncRetryService each exercise one
# facet of the `.async` DSL.
class AsyncEmailService < AsyncFixtureService; end
class AsyncQueueService < AsyncFixtureService; end
class AsyncPriorityService < AsyncFixtureService; end
class AsyncBlockService < AsyncFixtureService; end
class AsyncRetryService < AsyncFixtureService; end

# A base service configured with `.async` and the services beneath it, so the
# job hierarchy can be seen to follow the service hierarchy: one subclass
# inherits the base's job configuration, the other overrides it.
class AsyncInheritingBaseService < AsyncFixtureService; end
class AsyncInheritingService < AsyncInheritingBaseService; end
class AsyncOverridingService < AsyncInheritingBaseService; end

# Never configured with `.async`, so its queue is whatever ActiveJob's default is.
class AsyncUnconfiguredService < AsyncFixtureService; end

# Namespaced fixture — its sibling job is AsyncNamespace::DeliverServiceJob.
module AsyncNamespace
  class DeliverService < AsyncFixtureService; end
end
