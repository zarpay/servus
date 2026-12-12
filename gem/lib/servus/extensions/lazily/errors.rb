# frozen_string_literal: true

module Servus
  module Extensions
    module Lazily
      # Errors raised by lazy record resolution.
      module Errors
        # Base class for every lazy resolution error.
        class LazilyError < StandardError; end

        # Raised when a +lazily+ input is nil and the resolver is not declared
        # +optional: true+.
        class NotFoundError < LazilyError; end
      end
    end
  end
end
