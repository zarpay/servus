# frozen_string_literal: true

module Servus
  module Extensions
    module Async
      # Abstract ActiveJob base class. {Call} generates one named subclass per
      # service; the job runs its service through {Servus::Base.call}.
      #
      # @example
      #   Treasury::TransferGold::ServiceJob.servus_service
      #   # => Treasury::TransferGold::Service
      class Job < ActiveJob::Base
        # @return [Class<Servus::Base>, nil] the service this job runs
        class_attribute :servus_service

        # @param args [Hash] keyword arguments for the service
        # @return [Servus::Response] the service's result
        def perform(**args)
          self.class.servus_service.call(**args)
        end
      end
    end
  end
end
