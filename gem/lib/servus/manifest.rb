# frozen_string_literal: true

# Servus's manifest: {Servus.manifest}.
module Servus
  # A description of everything Servus knows about an application: its
  # services, events, guards and error catalog, as plain JSON-ready data.
  #
  # It describes the classes that are loaded. In Rails, eager load first, as
  # the +servus:manifest+ and +servus:describe+ tasks do.
  #
  # @example
  #   Servus.manifest[:services].find { |s| s[:name] == 'Treasury::TransferGold::Service' }
  #
  # @see Servus.manifest
  class Manifest
    # @return [Hash] +services+, +events+, +guards+ and +errors+
    def to_h
      { services: services, events: events, guards: guards, errors: errors }
    end

    # Finds the entry for a service, event or guard by class name, an event
    # by its name, or a catalog code.
    #
    # @param name [String]
    # @return [Hash, nil]
    def find(name)
      find_service(name) || find_event(name) || find_guard(name) || find_code(name)
    end

    # @return [Array<Hash>] one entry per named service
    def services
      named(Servus::Base.descendants).map { |service| service_entry(service) }
    end

    # @return [Array<Hash>] one entry per registered event
    def events
      emitters = emitters_by_event
      registered_events.map { |event| event_entry(event, emitters) }
    end

    # @return [Array<Hash>] one entry per named guard
    def guards
      named(Servus::Guard.descendants).map { |guard| { name: guard.name } }
    end

    # @return [Hash] the catalog's +kinds+ and +codes+
    def errors
      catalog = Servus::Errors.catalog
      { kinds: catalog.kinds.to_h,
        codes: catalog.codes.map { |code| code_entry(catalog[code], catalog.kinds) } }
    end

    private

    def find_service(name)
      services.find { |service| service[:name] == name }
    end

    def find_event(name)
      events.find { |event| event[:class] == name || event[:name].to_s == name }
    end

    def find_guard(name)
      guards.find { |guard| guard[:name] == name }
    end

    def find_code(name)
      errors[:codes].find { |code| code[:code].to_s == name }
    end

    # Classes reachable by their name. Leaves out anonymous classes, and
    # classes that code reloading has replaced under the same name.
    def named(classes)
      classes.select { |klass| klass.name && klass.name.safe_constantize.equal?(klass) }.sort_by(&:name)
    end

    def service_entry(service)
      {
        name: service.name,
        schemas: schemas_of(service),
        rescue_from: service.rescuable_configs.map { |declaration| rescue_entry(declaration) },
        emits: emissions_of(service),
        lazily: lazily_of(service),
        async: async_of(service)
      }
    end

    def schemas_of(klass)
      klass.schema_types.to_h { |type| [type, klass.schema_for(type)] }.compact
    end

    def rescue_entry(declaration)
      { exceptions: declaration.exceptions.map(&:name), code: declaration.use,
        handled_by: declaration.use ? :code : :block }
    end

    def emissions_of(service)
      service.event_emissions.flat_map do |trigger, emissions|
        emissions.map do |emission|
          { event: emission[:event_name], on: trigger,
            conditional: !(emission[:if_condition].nil? && emission[:unless_condition].nil?) }
        end
      end
    end

    def lazily_of(service)
      return {} unless service.respond_to?(:lazy_resolvers)

      service.lazy_resolvers.transform_values do |resolver|
        { finds: resolver[:klass].name, by: resolver[:by], optional: resolver[:optional] }
      end
    end

    def async_of(service)
      return nil unless service.respond_to?(:servus_job_class)

      job = service.servus_job_class
      { job: job.name, queue: job.queue_name.respond_to?(:call) ? nil : job.queue_name, priority: job.priority }
    rescue Servus::Events::Errors::Error
      nil
    end

    def registered_events
      Servus::Events::Bus.send(:events).values.uniq.sort_by { |event| event.event_name.to_s }
    end

    def event_entry(event, emitters)
      {
        name: event.event_name,
        class: event.name,
        schema: event.schema_for(:payload),
        enqueues: event.invocations.map { |invocation| invocation_entry(invocation) },
        emitted_by: emitters.fetch(event.event_name, [])
      }
    end

    def invocation_entry(invocation)
      options = invocation[:options]
      { service: invocation[:service_class].name,
        conditional: options.key?(:if) || options.key?(:unless),
        **options.except(:if, :unless) }
    end

    def emitters_by_event
      named(Servus::Base.descendants).each_with_object(Hash.new { |h, k| h[k] = [] }) do |service, index|
        service.event_emissions.each_value do |emissions|
          emissions.each { |emission| index[emission[:event_name]] |= [service.name] }
        end
      end
    end

    def code_entry(entry, kinds)
      { code: entry.code, kind: entry.kind, status: kinds.status(entry.kind),
        description: entry.description, message: entry.message, data: entry.data_schema }
    end
  end

  # Everything Servus knows about the application's loaded services, events,
  # guards and error catalog.
  #
  # @return [Hash]
  # @see Servus::Manifest
  def self.manifest
    Manifest.new.to_h
  end
end
