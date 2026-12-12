# frozen_string_literal: true

module Servus
  module Extensions
    module Async
      # Abstract ActiveJob base class. {Call} generates one named subclass per
      # service; the job runs its service through {Servus::Base.call}.
      #
      # A job carries the {Servus::Context} it was enqueued in, with the call
      # or event that enqueued it as its cause, and runs its service in it.
      #
      # @example
      #   Treasury::TransferGold::ServiceJob.servus_service
      #   # => Treasury::TransferGold::Service
      class Job < ActiveJob::Base
        # @return [Class<Servus::Base>, nil] the service this job runs
        class_attribute :servus_service

        # @return [Hash, nil] the context the job was enqueued in, as {Servus::Context#to_job} wrote it
        attr_accessor :servus_context

        # Takes the context of the code that builds the job, which is the code
        # that enqueues it, with {Servus::Config#default_context} laid over it.
        def initialize(...)
          super
          @servus_context = Servus::Context.refreshed(self) { Servus::Context.current.to_job }
        end

        # @return [Hash]
        def serialize
          # Serialized as ActiveJob serializes arguments, so a Symbol or a
          # Time in the context arrives on the worker as itself.
          super.merge('servus_context' => ActiveJob::Arguments.serialize([servus_context]).first)
        end

        # @param job_data [Hash]
        def deserialize(job_data)
          super
          saved = job_data['servus_context']
          return if saved.nil?

          self.servus_context = ActiveJob::Arguments.deserialize([saved]).first.to_h
        end

        # @param args [Hash] keyword arguments for the service
        # @return [Servus::Response] the service's response
        def perform(**args)
          run_in_context { self.class.servus_service.call(**args) }
        end

        private

        # The context the job was enqueued in. A job enqueued outside any
        # work has no correlation, and starts in the configured default
        # context, laid over what it carried.
        def run_in_context(&)
          Servus::Context.restore(servus_context) do
            next yield if Servus::Context.current.correlation_id

            Servus::Context.with_default(self, correlation_id: job_id, &)
          end
        end
      end
    end
  end
end
