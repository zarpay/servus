# frozen_string_literal: true

namespace :servus do
  desc 'Print the Servus manifest: every service, event, guard and catalog code, as JSON'
  task manifest: :environment do
    Rails.application.eager_load!
    puts JSON.pretty_generate(Servus.manifest.as_json)
  end

  desc 'Describe one service, event or guard by class name, or a catalog code: rails "servus:describe[Name]"'
  task :describe, [:name] => :environment do |_task, args|
    name = args[:name].to_s
    abort 'Give a class name or a code: rails "servus:describe[Treasury::TransferGold::Service]"' if name.empty?

    Rails.application.eager_load!
    manifest = Servus.manifest
    entry = manifest[:services].find { |service| service[:name] == name } ||
            manifest[:events].find { |event| event[:class] == name || event[:name].to_s == name } ||
            manifest[:guards].find { |guard| guard[:name] == name } ||
            manifest[:errors][:codes].find { |code| code[:code].to_s == name }
    abort "Servus knows nothing named #{name}" unless entry

    puts entry.as_json.to_yaml
  end
end
