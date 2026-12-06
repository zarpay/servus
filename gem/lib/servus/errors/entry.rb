# frozen_string_literal: true

module Servus
  module Errors
    # One error a team has catalogued.
    #
    # @!attribute [r] code
    #   @return [Symbol] the dotted path to the entry, such as +:"treasury.insufficient_funds"+
    # @!attribute [r] kind
    #   @return [Symbol]
    # @!attribute [r] description
    #   @return [String, nil] for the team and exported docs; never sent to clients
    # @!attribute [r] message
    #   @return [String, Hash{Symbol => String}, nil] one message, or one per locale
    # @!attribute [r] data
    #   @return [Hash, nil] the JSON schema a failure's data must match
    # @!attribute [r] source
    #   @return [String, nil] the file the entry was read from
    Entry = Struct.new(:code, :kind, :description, :message, :data, :source, keyword_init: true) do
      # @return [Hash, nil] {#data} compiled, with every +$ref+ resolved
      def data_schema
        return unless data

        @data_schema ||= Servus::Schema.compile(data, context: "error #{code} data schema")
      end

      # @return [Array<String>] the groups the code sits under, outermost first
      def groups
        segments = code.to_s.split('.')
        (1...segments.size).map { |length| segments.first(length).join('.') }
      end
    end
  end
end
