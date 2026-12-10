# frozen_string_literal: true

module Servus
  module Schema
    # Memoized +$ref+ resolutions, and the generation counter that invalidates
    # whatever was compiled from them.
    #
    # An entry holds a ref's target before sibling keys are merged over it, so
    # one entry serves every place the ref is used.
    class Cache
      # @return [Integer] advanced by {#invalidate!}
      attr_reader :generation

      def initialize
        @entries    = {}
        @generation = 0
        @mutex      = Mutex.new
      end

      # The memoized resolution of +ref+, computed by the block on a miss. A block
      # that raises leaves no entry behind.
      #
      # @param ref [String]
      # @return [Object] the resolved target
      def resolve(ref)
        cached = @entries[ref]
        return cached unless cached.nil?

        resolved = yield
        @mutex.synchronize { @entries[ref] = resolved }
        resolved
      end

      # Discards every resolution and advances {#generation}.
      def invalidate!
        @mutex.synchronize do
          @entries     = {}
          @generation += 1
        end
      end

      # @return [Integer] the number of memoized resolutions
      def size
        @entries.size
      end
    end
  end
end
