# frozen_string_literal: true

module Servus
  module Schema
    # Resolves the +$ref+s in a schema against the {Servus::Schema} registry,
    # leaving a schema with no refs in it. One instance per compile.
    #
    # Keys beside a +$ref+ override the resolved target. This differs from JSON
    # Schema 2019-09 and later, where they are a second subschema.
    #
    # Siblings are merged onto an already-resolved target, which is what lets
    # the target be cached whatever the call site.
    class Compiler
      # Nesting depth at which {DepthExceededError} is raised. A guard against
      # runaway input, separate from the cycle check in {#resolve_ref}.
      MAX_DEPTH = 100

      # Document-level keys dropped from a fragment when it is spliced into
      # another schema, where they would no longer describe the document.
      METADATA_KEYS = %w[$schema $id id].freeze

      # @param context [String, nil] names the schema in error messages
      def initialize(context: nil)
        @context = context
        @path    = []
      end

      # @param schema [Object] the authored schema
      # @return [Object] the schema with every +$ref+ replaced
      # @raise [Error] if a ref cannot be resolved
      def compile(schema)
        resolve(schema, 0)
      end

      private

      def resolve(node, depth)
        raise DepthExceededError, contextualize(depth_message) if depth > MAX_DEPTH

        case node
        when Hash  then resolve_hash(node, depth)
        when Array then node.map { |item| resolve(item, depth + 1) }
        else node
        end
      end

      def resolve_hash(node, depth)
        return resolve_ref_node(node, depth) if node.key?('$ref') || node.key?(:$ref)

        node.transform_values { |value| resolve(value, depth + 1) }
      end

      # Sibling keys are merged over the ref's target, which must then be a
      # schema (a Hash) to merge them into.
      def resolve_ref_node(node, depth)
        ref      = node['$ref'] || node[:$ref]
        target   = resolve_ref(ref)
        siblings = node.reject { |key, _| key.to_s == '$ref' }
        return target if siblings.empty?

        unless target.is_a?(Hash)
          message = "#{ref.inspect} points at #{target.inspect}, which is not a schema, " \
                    'so the keys beside the $ref cannot be merged into it.'

          raise InvalidRefError, contextualize(message)
        end

        target.merge(resolve_hash(siblings, depth))
      end

      # Resolves one ref to its target, refusing a cycle.
      def resolve_ref(value)
        ref = with_context { Ref.parse(value) }

        raise CircularReferenceError, contextualize(circular_message(ref)) if @path.include?(ref.value)

        @path.push(ref.value)
        begin
          Schema.cache.resolve(ref.value) { expand(ref) }
        ensure
          @path.pop
        end
      end

      # Looks the ref's target up in the registry and resolves the refs inside it.
      def expand(ref)
        target   = with_context { Schema.fetch(ref.key, *ref.segments) }
        resolved = resolve(target, 0)

        strip_metadata(resolved)
      end

      def strip_metadata(node)
        return node unless node.is_a?(Hash)
        return node unless node.keys.map(&:to_s).intersect?(METADATA_KEYS)

        node.reject { |key, _| METADATA_KEYS.include?(key.to_s) }
      end

      # Re-raises a schema error with this compile's context. It wraps a single
      # foreign call, so an error is decorated once on its way out.
      def with_context
        yield
      rescue Error => e
        raise e.class, contextualize(e.message)
      end

      # Appends the schema being compiled and the ref chain that led here.
      def contextualize(message)
        parts = [message]
        parts << "while compiling #{@context}" if @context
        parts << "(resolution path: #{@path.join(' -> ')})" if @path.length > 1

        parts.join("\n  ")
      end

      def circular_message(ref)
        "circular $ref detected: #{(@path + [ref.value]).join(' -> ')}"
      end

      def depth_message
        "schema nests more than #{MAX_DEPTH} levels deep. This is a runaway guard — " \
          'if the schema is legitimately this deep, flatten it into registered fragments.'
      end
    end
  end
end
