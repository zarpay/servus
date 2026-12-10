# frozen_string_literal: true

module Servus
  module Extensions
    # Adds {Call#transaction} to {Servus::Base} when ActiveRecord loads.
    module Transaction
      require 'servus/extensions/transaction/call'

      # Namespace marker for the transaction extension.
      module Ext; end
    end
  end
end
