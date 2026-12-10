# frozen_string_literal: true

namespace :servus do
  desc 'Print the Servus manifest as JSON: every service, event, guard and catalog code'
  task manifest: :environment do
    Rails.application.eager_load!

    puts JSON.pretty_generate(Servus::Manifest.new.to_h.as_json)
  end

  desc 'Describe one service, event, guard or catalog code: rails "servus:describe[Treasury::TransferGold::Service]"'
  task :describe, [:name] => :environment do |_task, args|
    Rails.application.eager_load!

    entry = Servus::Manifest.new.find(args[:name].to_s)
    abort "Servus knows nothing named #{args[:name].inspect}" unless entry

    puts entry.as_json.to_yaml
  end
end
