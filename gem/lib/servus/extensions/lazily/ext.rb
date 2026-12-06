# frozen_string_literal: true

module Servus
  module Extensions
    # Resolves service inputs given as a record or as the value to find it by.
    #
    # @see Servus::Extensions::Lazily::Call
    module Lazily
      require 'servus/extensions/lazily/errors'
      require 'servus/extensions/lazily/resolver'
      require 'servus/extensions/lazily/call'

      # Namespace marker for the lazily extension.
      module Ext; end
    end
  end
end
