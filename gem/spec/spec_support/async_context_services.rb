# frozen_string_literal: true

require 'servus/extensions/async'

# Services with real constants, so their jobs have names to serialize.
module AsyncContext
  # Records the context each run sees.
  class Probe < Servus::Base
    class << self
      def seen = (@seen ||= [])
    end

    schema arguments: {
      type: 'object',
      properties: {
        from: { type: 'string' },
        vault_id: { type: 'integer' }
      }
    }

    def call
      self.class.seen << Servus.context
      complete({})
    end
  end

  # Enqueues Probe from inside a call, and records its own context.
  class Enqueuer < Servus::Base
    class << self
      def seen = (@seen ||= [])
    end

    def call
      self.class.seen << Servus.context
      Probe.call_async(from: 'enqueuer')
      complete({})
    end
  end

  # Emits :async_context_event, whose handler enqueues Probe.
  class Emitter < Servus::Base
    class << self
      def seen = (@seen ||= [])
    end

    emits :async_context_event, on: :complete

    def call
      self.class.seen << Servus.context
      complete({ vault_id: 1 })
    end
  end
end
