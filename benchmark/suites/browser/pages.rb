# frozen_string_literal: true

# Real-browser flows (Playwright/Chromium): includes asset loading, JavaScript, Turbo and rendering.
module ReleaseBenchmark
  browser_flow("dashboard.projects.heavy", persona: :heavy) { |_ctx, browser| browser.visit("/dashboard/projects") }
  browser_flow("dashboard.groups.heavy", persona: :heavy) { |_ctx, browser| browser.visit("/dashboard/groups") }
  browser_flow("group.samples.index", persona: :owner) do |ctx, browser|
    browser.visit("/-/groups/#{escape_path(ctx.huge_group.full_path)}/-/samples")
  end
  browser_flow("group.samples.search", persona: :owner) do |ctx, browser|
    browser.visit("/-/groups/#{escape_path(ctx.huge_group.full_path)}/-/samples")
    browser.interact do |page|
      input = page.locator("input[name='q[name_or_puid_i_cont]']").first
      input.fill("000123")
      input.press("Enter")
    end
  end
  browser_flow("project.samples.next_page", persona: :owner) do |ctx, browser|
    browser.visit("/#{escape_path(ctx.huge_project.full_path)}/-/samples")
    browser.interact { |page| page.locator("nav.pagy a[href*='page=2']:visible").first.click }
  end
  browser_flow("sample.show.metadata", persona: :owner) do |ctx, browser|
    sample = ctx.memo(:browser_sample) { ctx.sample_in(ctx.huge_project, offset: 5) }
    browser.visit("/#{escape_path(ctx.huge_project.full_path)}/-/samples/#{sample.id}?tab=metadata")
  end
end
