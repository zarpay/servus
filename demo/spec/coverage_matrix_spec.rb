# frozen_string_literal: true

require "spec_helper"

# =============================================================================
# COVERAGE.md names real files
# =============================================================================
#
# COVERAGE.md is the claim that every Servus feature is used in this app and
# proven by a spec. This keeps the claim honest in the cheapest way: every
# app, config, lib or spec file a row names has to exist.
RSpec.describe "COVERAGE.md" do
  root = File.expand_path("..", __dir__)
  rows = File.readlines(File.join(root, "COVERAGE.md"), encoding: "UTF-8").grep(/\A\| /)
  named = %r!`((?:app|config|lib|spec|db)/[^`*{ ]+\.(?:rb|yml|erb|rake))`!
  paths = rows.join.scan(named).flatten.uniq

  it "names files" do
    expect(paths.size).to be > 50
  end

  paths.each do |path|
    it "names #{path}, which exists" do
      expect(File).to exist(File.join(root, path))
    end
  end
end
