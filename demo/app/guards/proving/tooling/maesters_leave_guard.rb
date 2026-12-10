# frozen_string_literal: true

module Proving
  module Tooling
    # =========================================================================
    # Proving::Tooling::MaestersLeaveGuard — no arguments, and no message
    # =========================================================================
    #
    # Features exercised:
    #   - A guard without an arguments schema, which takes no arguments
    #   - A code with no message in the catalog or in I18n, so the message is
    #     the kind in words
    #   - `failure(..., message:)`, replacing it for one failure
    #
    # The Citadel grants leave only while the archive is open. The archive's
    # hours are a class attribute so a spec can close it.
    class MaestersLeaveGuard < Servus::Guard
      class_attribute :archive_open, default: true

      def verify
        return if archive_open

        failure(:"proving.tooling.silent_refusal")
      end
    end
  end
end
