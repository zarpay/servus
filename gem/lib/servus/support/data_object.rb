# frozen_string_literal: true

require 'delegate'

module Servus
  module Support
    # Wraps a Hash so its keys can be read as methods, at any depth. Every
    # Hash method still works, and a value that is not a Hash is returned as
    # it is.
    #
    # @example
    #   data = DataObject.wrap({ user: { email: 'alice@example.com' } })
    #   data.user.email # => "alice@example.com"
    #   data[:user]     # => { email: "alice@example.com" }
    class DataObject < SimpleDelegator
      class << self
        # @param data [Object]
        # @return [DataObject, Array, Object] a Hash wrapped, an Array with its
        #   Hashes wrapped, or anything else unchanged
        def wrap(data)
          case data
          when Hash  then new(data)
          when Array then data.map { |item| wrap(item) }
          else data
          end
        end
      end

      private

      # Reads a key when called with no arguments and no block. Anything else
      # goes to the Hash.
      def method_missing(method_name, *args, &block)
        return super if args.any? || block

        hash = __getobj__
        if hash.key?(method_name.to_sym)
          self.class.wrap(hash[method_name.to_sym])
        elsif hash.key?(method_name.to_s)
          self.class.wrap(hash[method_name.to_s])
        else
          super
        end
      end

      def respond_to_missing?(method_name, include_private = false)
        hash = __getobj__
        hash.key?(method_name.to_sym) || hash.key?(method_name.to_s) || super
      end
    end
  end
end
