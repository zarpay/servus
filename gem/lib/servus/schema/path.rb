# frozen_string_literal: true

module Servus
  module Schema
    # Walks a path of literal keys into a registered fragment, for both
    # {Servus::Schema.fetch} and +$ref+ resolution. Segments are hash keys, not
    # JSON Pointer tokens: no +~0+/+~1+ unescaping and no array indexes.
    module Path
      class << self
        # @param fragment [Hash] the registered fragment
        # @param key [String] the fragment key, for the error message
        # @param path [Array<String>]
        # @return [Object] the value at the path, or the fragment for an empty path
        # @raise [RefNotFoundError] if a segment is not present
        def walk(fragment, key, path)
          current = fragment

          path.each do |segment|
            unless current.is_a?(Hash) && current.key?(segment)
              raise RefNotFoundError, message_for(key, path, segment, current)
            end

            current = current[segment]
          end

          current
        end

        private

        def message_for(key, path, segment, current)
          problem = "#{path.join('/').inspect} could not be resolved in schema fragment #{key.inspect}: " \
                    "#{segment.inspect} is not present."

          problem + available_in(current)
        end

        # What the reader could have written instead.
        def available_in(current)
          return " #{current.class} is not a Hash, so it has no keys to walk into." unless current.is_a?(Hash)

          names = current.keys.map(&:to_s).sort
          " Available keys: #{names.map(&:inspect).join(', ')}."
        end
      end
    end
  end
end
