# frozen_string_literal: true

module Servus
  module Errors
    # Resolves the message of an error that was given none where it was made.
    #
    # @api private
    module Message
      class << self
        # @param error [Servus::Error]
        # @return [String]
        def for(error)
          template = translated(error) || catalogued(error.entry)
          return interpolate(template, error.data) if template

          error.entry&.description || error.kind.to_s.tr('_', ' ').capitalize
        end

        private

        def translated(error)
          key = :"servus.errors.#{error.code}"
          I18n.t(key, default: nil) if I18n.exists?(key)
        end

        def catalogued(entry)
          case entry&.message
          when Hash   then localized(entry.message)
          when String then entry.message
          end
        end

        def localized(messages)
          messages = messages.transform_keys(&:to_sym)
          messages[I18n.locale] || messages[I18n.default_locale] || messages.values.first
        end

        # A template that names data the failure did not carry is returned as written.
        def interpolate(template, data)
          values = data.is_a?(Support::DataObject) ? data.to_h.transform_keys(&:to_sym) : {}
          return template if values.empty?

          format(template, values)
        rescue KeyError, ArgumentError
          template
        end
      end
    end
  end
end
