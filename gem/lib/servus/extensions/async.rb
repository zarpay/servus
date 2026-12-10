# frozen_string_literal: true

module Servus
  module Extensions
    # Runs services in background jobs through ActiveJob.
    #
    # @see Servus::Extensions::Async::Call
    module Async
      require 'active_support/core_ext/module/introspection' # Module#module_parent
      require 'active_support/core_ext/string/inflections' # String#demodulize
      require 'active_support/core_ext/class/subclasses' # Class#descendants

      require 'servus/extensions/async/errors'
      require 'servus/extensions/async/job'
      require 'servus/extensions/async/configured_call'
      require 'servus/extensions/async/call'

      class << self
        # Adds async support to {Servus::Base} and generates job classes for the
        # services already defined.
        #
        # Installation waits for ActiveJob to load, and services named by an
        # event's +enqueue+ are often loaded before that. Without the backfill
        # they would have no job constant for a worker to resolve.
        #
        # @return [void]
        def install!
          Servus::Base.extend(Call)

          Servus::Base.descendants.each do |service|
            next if service.name.nil?

            # After a code reload the old class object is still a descendant,
            # but its name now points at the new class. Skip the stale one.
            current_class = service.name.safe_constantize
            next unless current_class.equal?(service)

            service.servus_job_class
          end
        end
      end
    end
  end
end
