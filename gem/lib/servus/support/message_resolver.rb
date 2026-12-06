# frozen_string_literal: true

module Servus
  module Support
    # Turns a message template into a string: a String is interpolated, a
    # Symbol is an I18n key, a Hash holds one string per locale, and a Proc
    # is called.
    #
    # @example
    #   MessageResolver.new(template: 'Hello, %<name>s!', data: { name: 'World' }).resolve
    #   # => "Hello, World!"
    class MessageResolver
      # @return [String, Symbol, Hash, Proc, nil] the message template
      attr_reader :template

      # @return [Hash, Proc, nil] the interpolation data or data-providing block
      attr_reader :data

      # @return [String, nil] the I18n scope prefix for symbol templates
      attr_reader :i18n_scope

      # @param template [String, Symbol, Hash, Proc, nil] the message template
      # @param data [Hash, Proc, nil] interpolation data, or a block returning it
      # @param i18n_scope [String, nil] prefix for a Symbol template's I18n key
      def initialize(template:, data: nil, i18n_scope: nil)
        @template   = template
        @data       = data
        @i18n_scope = i18n_scope
      end

      # @param context [Object, nil] the object a Proc template or data block runs on
      # @return [String] the message, interpolated
      def resolve(context: nil)
        resolved_template = resolve_template(context)
        resolved_data     = resolve_data(context)

        interpolate(resolved_template, resolved_data)
      end

      private

      def resolve_template(context)
        case template
        when Symbol then resolve_i18n_template
        when Proc   then resolve_proc_template(context)
        when Hash   then resolve_locale_template
        else             template.to_s
        end
      end

      # The translation, or the key in words when there is none.
      def resolve_i18n_template
        key = build_i18n_key
        fallback = humanize_symbol(template)

        if defined?(I18n)
          I18n.t(key, default: fallback)
        else
          fallback
        end
      end

      # A key with a dot is taken as written. Any other gets the scope.
      def build_i18n_key
        return template if template.to_s.include?('.')
        return template unless i18n_scope

        "#{i18n_scope}.#{template}"
      end

      def humanize_symbol(sym)
        sym.to_s.tr('_', ' ').capitalize
      end

      def resolve_proc_template(context)
        result = context ? context.instance_exec(&template) : template.call
        result.to_s
      end

      def resolve_locale_template
        locale = current_locale
        (template[locale] || template[:en] || template.values.first).to_s
      end

      def current_locale
        defined?(I18n) ? I18n.locale : :en
      end

      def resolve_data(context)
        case data
        when Proc then context ? context.instance_exec(&data) : data.call
        when Hash then data
        else           {}
        end
      end

      # A template that names data it was not given is returned as written.
      def interpolate(template_str, data_hash)
        return template_str if data_hash.empty?

        template_str % data_hash
      rescue KeyError, ArgumentError => e
        warn "MessageResolver interpolation failed: #{e.message}"
        template_str
      end
    end
  end
end
