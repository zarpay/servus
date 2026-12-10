# frozen_string_literal: true

module Servus
  module Support
    # +failures+: the catalog codes a service or a guard can fail with.
    #
    # A class that declares them is held to them: failing with any other code
    # raises {Servus::UndeclaredFailureError}, as a response that breaks its
    # schema does. A class that declares none is not checked. What a class
    # declares adds to what its parent class declares.
    #
    # A service can name a guard in place of its codes, and the guard's
    # declared codes count as the service's. The codes a service's
    # +rescue_from ... use:+ declarations name count as declared too.
    #
    # @example
    #   class Treasury::TransferGold::Service < ApplicationService
    #     failures SufficientGoldGuard, :"treasury.vault_sealed", :"treasury.house_rebellious"
    #   end
    module DeclaredFailures
      # Declares the codes this class can fail with, or returns them.
      #
      # @param entries [Array<Symbol, String, Class>] full catalog codes, and for
      #   a service, guard classes
      # @return [Array<Symbol>] every declared code, when called without entries
      # @raise [ArgumentError] for an entry that is neither a code nor a guard
      def failures(*entries)
        return declared_failures if entries.empty?

        entries.each { |entry| verify_failure_entry!(entry) }
        @failure_entries = own_failure_entries + entries
      end

      # @return [Boolean] whether this class, or a class above it, declares its failures
      def declares_failures?
        !own_failure_entries.empty? || (superclass.respond_to?(:declares_failures?) && superclass.declares_failures?)
      end

      # Every code this class declares: its own, its guards', its
      # +rescue_from+ codes, and its parent class's.
      #
      # @return [Array<Symbol>]
      # @raise [Servus::Errors::UnknownCodeError] for a declared code the catalog does not have
      def declared_failures
        inherited = superclass.respond_to?(:declared_failures) ? superclass.declared_failures : []
        codes = own_failure_entries.flat_map { |entry| codes_of(entry) } + rescue_from_codes
        (inherited + codes).uniq.each { |code| Errors.verify_code!(code) }
      end

      # Raises unless this class may fail with +error+'s code.
      #
      # @api private
      # @param error [Servus::Error]
      # @return [void]
      # @raise [Servus::UndeclaredFailureError]
      def verify_declared_failure!(error)
        return unless declares_failures?
        return if declared_failures.include?(error.code)

        raise UndeclaredFailureError,
              "#{name || inspect} failed with #{error.code}, which it does not declare. " \
              "Add it to `failures`, which lists: #{declared_failures.join(', ')}"
      end

      private

      def own_failure_entries
        @failure_entries || []
      end

      def codes_of(entry)
        entry.is_a?(Class) ? entry.declared_failures : [entry.to_sym]
      end

      def rescue_from_codes
        return [] unless respond_to?(:rescuable_configs)

        rescuable_configs.filter_map(&:use).map(&:to_sym)
      end

      def verify_failure_entry!(entry)
        return if entry.is_a?(Symbol) || entry.is_a?(String)
        return if entry.is_a?(Class) && entry < Servus::Guard && self <= Servus::Base

        raise ArgumentError, "failures takes catalog codes#{', and guard classes' if self <= Servus::Base}; " \
                             "got #{entry.inspect}"
      end
    end
  end
end
