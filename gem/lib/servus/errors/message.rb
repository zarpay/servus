# frozen_string_literal: true

module Servus
  module Errors
    # Resolves the message of an error that was given none where it was made.
    # {Servus::Error#message} calls it each time the message is read, so the
    # message follows the reader's locale.
    #
    # @api private
    module Message
      class << self
        # The first of: the I18n key +servus.errors.<code>+, the catalog
        # entry's message, the kind in words. A template is filled in with
        # the error's data.
        #
        # @param error [Servus::Error]
        # @return [String]
        def for(error)
          template = I18n.t(:"servus.errors.#{error.code}", default: nil)
          template ||= error.entry.message if error.entry
          return error.kind.to_s.humanize if template.nil?

          I18n.interpolate(template, values_from(error.data))
        end

        private

        # Only a Hash of data can fill a template.
        def values_from(data)
          return {} unless data.is_a?(Support::DataObject)

          data.to_h.transform_keys(&:to_sym)
        end
      end
    end
  end
end
