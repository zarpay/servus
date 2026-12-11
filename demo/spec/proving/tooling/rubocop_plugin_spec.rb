# frozen_string_literal: true

require "rails_helper"
require "json"
require "rubocop"

# The Servus RuboCop plugin, run over the demo the way an app runs it:
# loaded through RuboCop's `plugins:` and reading the app's own catalog.
RSpec.describe "The Servus RuboCop plugin" do
  def offenses_in(*paths)
    Dir.mktmpdir do |dir|
      config = File.join(dir, ".rubocop.yml")
      output = File.join(dir, "offenses.json")

      File.write(config, <<~YAML)
        plugins:
          - servus:
              require_path: rubocop/servus
        AllCops:
          TargetRubyVersion: 3.3
          NewCops: disable
          SuggestExtensions: false
          DisabledByDefault: true
        Servus/KnownCode:
          Enabled: true
          CatalogPaths:
            - #{Rails.root.join("config/servus/codes/*.yml")}
        Servus/NoInitialize:
          Enabled: true
      YAML

      arguments = ["--config", config, "--format", "json", "--out", output, "--cache", "false"]
      RuboCop::CLI.new.run(arguments + paths.map { |path| Rails.root.join(path).to_s })

      JSON.parse(File.read(output))["files"].flat_map do |file|
        file["offenses"].map { |offense| offense.merge("path" => file["path"]) }
      end
    end
  end

  # app/ and config/ hold one wrong code, on purpose: the misspelt handler
  # that proves call_service refuses a code the catalog lacks.
  it "finds only the misspelt handler code in the app" do
    offenses = offenses_in("app", "config")

    expect(offenses.map { |offense| [File.basename(offense["path"]), offense["message"]] }).to eq(
      [
        [
          "handlers_controller.rb",
          "`proving_http.petition.denide` is not a code or group in the code catalog. " \
          "Did you mean `proving_http.petition.denied`?"
        ]
      ]
    )
  end
end
