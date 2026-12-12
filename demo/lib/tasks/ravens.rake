# frozen_string_literal: true

# =============================================================================
# Raven tasks
# =============================================================================
#
# Features exercised:
#   - .call_async from a rake task
#   - Event.emit from a rake task
#
#     bin/rails "ravens:decree[1,The king is dead]"
#     bin/rails "ravens:request[1,Send word to Winterfell]"
#
# Neither task does the work. Both return as soon as a job is enqueued.
namespace :ravens do
  desc "Broadcast a decree from a house to the realm, in the background"
  task :decree, %i[house_id message] => :environment do |_task, args|
    Ravens::BroadcastDecree::Service.call_async(house_id: args.house_id.to_i, message: args.message)
  end

  desc "Ask for one raven to be sent from a house"
  task :request, %i[house_id message] => :environment do |_task, args|
    RavenRequestedEvent.emit(house_id: args.house_id.to_i, message: args.message)
  end
end
