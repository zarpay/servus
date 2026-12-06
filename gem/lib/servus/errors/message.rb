# frozen_string_literal: true

module Servus
  module Errors
    # Resolves the message of an error that was given none where it was made.
    #
    # @api private
    module Message
      class << self
        # The first of: the I18n key +servus.errors.<code>+, the catalog
        # entry's message, the kind in words.
        #
        # @param error [Servus::Error]
        # @return [String]
        def for(error)
          template = translated(error) || catalogued(error.entry)
          return kind_in_words(error) unless template

          I18n.interpolate(template, values_from(error.data))
        end

        private

        def translated(error)
          I18n.t(:"servus.errors.#{error.code}", default: nil)
        end

        def catalogued(entry)
          case entry&.message
          when String then entry.message
          when Hash   then for_locale(entry.message)
          end
        end

        # The message for the current locale, else the default locale, else the first listed.
        def for_locale(messages)
          messages = messages.transform_keys(&:to_sym)

          messages[I18n.locale] || messages[I18n.default_locale] || messages.values.first
        end

        def kind_in_words(error)
          error.kind.to_s.humanize
        end

        # Only a Hash of data can fill a template.
        def values_from(data)
          data.is_a?(Support::DataObject) ? data.to_h.transform_keys(&:to_sym) : {}
        end
      end
    end
  end
end
