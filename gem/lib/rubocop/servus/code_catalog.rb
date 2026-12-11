# frozen_string_literal: true

require 'yaml'

module RuboCop
  module Servus
    # The codes and groups named in a set of code catalog files, for
    # Servus/KnownCode. A plain YAML read: it does not load Servus.
    class CodeCatalog
      attr_reader :codes, :groups

      @cache = {}

      class << self
        # Reads the files once for each set of files and modification times.
        #
        # @param files [Array<String>]
        # @return [CodeCatalog]
        def read(files)
          key = files.map { |file| [file, File.mtime(file)] }

          @cache[key] ||= new(files)
        end
      end

      # @param files [Array<String>]
      def initialize(files)
        @codes  = []
        @groups = []

        files.each do |file|
          document = YAML.safe_load_file(file, aliases: true)
          collect(document['codes'], nil) if document.is_a?(Hash)
        end
      end

      private

      # An entry is a Hash with a kind. Any other Hash is a group of entries.
      def collect(section, prefix)
        return unless section.is_a?(Hash)

        section.each do |key, value|
          next unless value.is_a?(Hash)

          name = [prefix, key].compact.join('.')
          next @codes << name if value.key?('kind')

          @groups << name
          collect(value, name)
        end
      end
    end
  end
end
