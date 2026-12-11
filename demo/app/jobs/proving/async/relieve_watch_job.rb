# frozen_string_literal: true

module Proving
  module Async
    # ===========================================================================
    # Proving::Async::RelieveWatchJob — the app's own job, not Servus's
    # ===========================================================================
    #
    # Written by hand, before anyone wrote Proving::Async::RelieveWatch, whose
    # generated job would have had this name. Servus must not overwrite it:
    # see app/services/proving/async/relieve_watch.rb.
    #
    # It relieves every watch at once, by calling the service for each house.
    class RelieveWatchJob < ApplicationJob
      queue_as :castle_black

      def perform
        House.find_each { |house| RelieveWatch.call(house_id: house.id) }
      end
    end
  end
end
