# frozen_string_literal: true

module Servus
  module Testing
    # Records the calls a block makes to a service, for the RSpec matchers and
    # the Minitest assertions alike. It needs no mocking library.
    #
    # A synchronous call runs the service as usual, so the caller gets its
    # real response. An async call is recorded and no job is enqueued: both
    # +call_async+ and +set(...).call_async+ go through +enqueue_async+.
    module CallRecorder
      extend self

      # Runs the block and returns the arguments of each call it made.
      #
      # @param service_class [Class]
      # @param async [Boolean] record +call_async+ rather than +call+
      # @yield the code under test
      # @return [Array<Hash>]
      def record(service_class, async:, &)
        calls       = []
        method_name = async ? :enqueue_async : :call
        original    = service_class.method(method_name)
        recorder    = recorder_for(calls, original, async:)

        while_replaced(service_class, method_name, recorder, &)
        calls
      end

      private

      # Runs the block with the class method replaced, and puts it back after.
      def while_replaced(service_class, method_name, recorder)
        own_method = own_class_method(service_class, method_name)
        replace(service_class, method_name, recorder)

        yield
      ensure
        restore(service_class, method_name, own_method)
      end

      def recorder_for(calls, original, async:)
        async ? async_recorder(calls) : sync_recorder(calls, original)
      end

      # Records the call, then runs the service.
      def sync_recorder(calls, original)
        proc do |**args|
          calls << args
          original.call(**args)
        end
      end

      # Records the call, and enqueues nothing.
      def async_recorder(calls)
        proc do |args, _options|
          calls << args
          nil
        end
      end

      # The class's own definition of the method, if it has one, so it can
      # be put back. An inherited one comes back by itself.
      def own_class_method(service_class, method_name)
        singleton = service_class.singleton_class
        defined   = singleton.instance_methods(false) + singleton.private_instance_methods(false)
        return nil unless defined.include?(method_name)

        singleton.instance_method(method_name)
      end

      def replace(service_class, method_name, recorder)
        service_class.singleton_class.send(:define_method, method_name, &recorder)
      end

      def restore(service_class, method_name, own_method)
        singleton = service_class.singleton_class
        singleton.send(:remove_method, method_name)
        singleton.send(:define_method, method_name, own_method) if own_method
      end
    end
  end
end
