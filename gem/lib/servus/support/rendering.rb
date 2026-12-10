# frozen_string_literal: true

module Servus
  module Support
    # Turns values into what logs and notifications show: a record as its
    # class and id, never every column it holds.
    #
    # @api private
    module Rendering
      # @param value [Object]
      # @return [Object] +value+ with records, relations and value objects replaced
      def self.render(value)
        case value
        when Hash then value.transform_values { |item| render(item) }
        when Array then value.map { |item| render(item) }
        when DataObject then render(value.to_h)
        when Data, Struct then render(value.to_h)
        else render_object(value)
        end
      end

      def self.render_object(value)
        if record?(value)
          "#{value.class.name}##{value.id || 'new'}"
        elsif relation?(value)
          "#{value.klass.name}(relation)"
        else
          value
        end
      end

      def self.record?(value)
        defined?(ActiveRecord::Base) && value.is_a?(ActiveRecord::Base)
      end

      def self.relation?(value)
        defined?(ActiveRecord::Relation) && value.is_a?(ActiveRecord::Relation)
      end

      private_class_method :render_object, :record?, :relation?
    end
  end
end
