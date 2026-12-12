# frozen_string_literal: true

require "rake"

# =============================================================================
# Running the app's rake tasks from a spec
# =============================================================================
#
# The tasks under lib/tasks are loaded once for the suite. `run_task` invokes
# one by name; a task only runs once per process unless it is re-enabled, so
# the helper does that first.
module RakeTasks
  def run_task(name, *)
    Rake::Task[name].reenable
    Rake::Task[name].invoke(*)
  end
end

RSpec.configure do |config|
  config.include RakeTasks
  config.before(:suite) { Rails.application.load_tasks }
end
