# frozen_string_literal: true

module Servus
  module Extensions
    module Lazily
      # Resolves the raw value of a +lazily+ input to a record or a collection.
      class Resolver
        class << self
          # @param raw [Object] an instance, a lookup value, an Array, or nil
          # @param klass [Class] the model class
          # @param by [Symbol] the lookup column
          # @param name [Symbol] the input name, for the error message
          # @param optional [Boolean] resolve to +nil+ in place of raising
          # @return [Object, nil] the record or collection
          # @raise [Errors::NotFoundError] if +raw+ is nil and +optional+ is false
          def call(raw, klass:, by:, name:, optional: false)
            return raw if raw.is_a?(klass)

            if raw.nil?
              return nil if optional

              raise Errors::NotFoundError, "Couldn't find #{klass} (#{name} was nil)"
            end

            lookup(raw, klass: klass, by: by, optional: optional)
          end

          private

          # +.where+ already omits values that find no record, so arrays resolve the
          # same way whether optional or not.
          def lookup(raw, klass:, by:, optional:)
            return klass.where(by => raw) if raw.is_a?(Array)
            return klass.find_by(by => raw) if optional

            by == :id ? klass.find(raw) : klass.find_by!(by => raw)
          end
        end
      end
    end
  end
end
