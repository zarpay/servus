# frozen_string_literal: true

module Servus
  module Support
    # Checks that a value is plain data: strings, numbers, booleans, nil,
    # symbols, and arrays and hashes of them. That is what survives being
    # written to a job and read back unchanged, and what a subscriber can
    # send on as JSON.
    #
    # @api private
    module Plain
      SCALARS = [NilClass, TrueClass, FalseClass, Integer, Float, String, Symbol].freeze

      # The path to the first value in +value+ that is not plain data, or nil.
      #
      # @param value [Object]
      # @param path [String] where +value+ sits, for the message
      # @return [Array(String, Object), nil] the path and the offending value
      def self.offense(value, path = '')
        case value
        when *SCALARS then nil
        when Hash then hash_offense(value, path)
        when Array then array_offense(value, path)
        else [path.empty? ? '/' : path, value]
        end
      end

      def self.hash_offense(hash, path)
        hash.each do |key, item|
          return ["#{path}/#{key}", key] unless key.is_a?(String) || key.is_a?(Symbol)

          found = offense(item, "#{path}/#{key}")
          return found if found
        end
        nil
      end

      def self.array_offense(array, path)
        array.each_with_index do |item, index|
          found = offense(item, "#{path}/#{index}")
          return found if found
        end
        nil
      end

      private_class_method :hash_offense, :array_offense
    end
  end
end
