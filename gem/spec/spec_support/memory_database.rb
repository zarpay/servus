# frozen_string_literal: true

require 'active_record'

# One in-memory SQLite database for every spec that needs ActiveRecord. Each
# `establish_connection` to ':memory:' starts an empty database, so specs that
# connected on their own would drop each other's tables, depending on the
# order the files load. Connect through here, then define tables.
module MemoryDatabase
  class << self
    def connect!
      return if @connected

      ActiveRecord::Base.establish_connection(adapter: 'sqlite3', database: ':memory:')
      @connected = true
    end
  end
end
