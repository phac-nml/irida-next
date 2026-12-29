# frozen_string_literal: true

namespace :coverage do
  desc "Collate per-job SimpleCov resultsets into a single report"
  task :report do
    require "simplecov"

    SimpleCov.collate Dir["coverage-parts/*/.resultset.json"], "rails" do
      formats :html, :json
    end
  end
end
