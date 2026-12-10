# frozen_string_literal: true

require 'active_record'
require 'servus/extensions/lazily'

# Fake model class simulating ActiveRecord behavior
class FakeModel
  attr_reader :id, :email, :uuid

  class << self
    def find(id)
      raise ActiveRecord::RecordNotFound, "Couldn't find FakeModel with id=#{id}" if id == 999

      new(id: id)
    end

    def find_by!(**attrs)
      value = attrs.values.first
      raise ActiveRecord::RecordNotFound, "Couldn't find FakeModel" if ['missing', 999].include?(value)

      new(**attrs)
    end

    def find_by(**attrs)
      find_by!(**attrs)
    rescue ActiveRecord::RecordNotFound
      nil
    end

    def where(**attrs)
      values = Array(attrs.values.first).reject { |v| v == 999 }
      values.map { |v| new(id: v) }
    end
  end

  def initialize(id: nil, email: nil, uuid: nil)
    @id    = id
    @email = email
    @uuid  = uuid
  end
end

# Second fake model for multi-resolver tests
class FakeAccount
  attr_reader :id, :uuid

  class << self
    def find(id)
      new(id: id)
    end

    def find_by!(**attrs)
      value = attrs.values.first
      raise ActiveRecord::RecordNotFound, "Couldn't find FakeAccount" if value == 'missing'

      new(**attrs)
    end

    def find_by(**attrs)
      find_by!(**attrs)
    rescue ActiveRecord::RecordNotFound
      nil
    end

    def where(**attrs)
      values = Array(attrs.values.first).reject { |v| v == 'missing' }
      values.map { |v| new(uuid: v) }
    end
  end

  def initialize(id: nil, uuid: nil)
    @id   = id
    @uuid = uuid
  end
end

# Load the extension manually since we don't have a Railtie in tests
Servus::Extensions::Lazily.install!
