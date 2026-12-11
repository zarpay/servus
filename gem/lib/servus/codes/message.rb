# frozen_string_literal: true

module Servus
  module Codes
    # Resolves the message of a reason that was given none where it was made.
    # {Servus::Reason#message} calls it each time the message is read, so the
    # message follows the reader's locale.
    #
    # @api private
    module Message
      class << self
        # The first of: the I18n key +servus.errors.<code>+, the catalog
        # entry's message, the kind in words. A template is filled in with
        # the reason's data.
        #
        # @param reason [Servus::Reason]
        # @return [String]
        def for(reason)
          template = I18n.t(:"servus.errors.#{reason.code}", default: nil)
          template ||= reason.entry.message if reason.entry
          return reason.kind.to_s.humanize if template.nil?

          I18n.interpolate(template, values_from(reason.data))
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
