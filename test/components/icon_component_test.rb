# frozen_string_literal: true

require "view_component_test_case"

class IconComponentTest < ViewComponentTestCase
  class HelperProbeComponent < Component
    def call
      helpers.safe_join([
                          icon(:check, size: :sm, color: :primary),
                          icon(:x, size: :sm, color: :subdued)
                        ])
    end
  end

  test "normalizes symbol icon names" do
    component = IconComponent.new(:clipboard_text)

    assert_equal "clipboard-text", component.icon_name
  end

  test "renders icon with default classes" do
    render_inline(IconComponent.new(:clipboard_text))

    assert_selector "svg.clipboard-text-icon.size-6", count: 1
    assert_match(/text-slate-900/, page.native.to_html)
  end

  test "applies custom color and size" do
    render_inline(IconComponent.new(:check, color: :success, size: :sm))

    assert_selector "svg.check-icon.size-4", count: 1
    assert_match(/text-green-600/, page.native.to_html)
  end

  test "merges custom classes" do
    render_inline(IconComponent.new(:check, color: :primary, class: "custom-class"))

    assert_selector "svg.custom-class.check-icon", count: 1
    assert_match(/text-primary-600/, page.native.to_html)
  end

  test "supports classes alias" do
    render_inline(IconComponent.new(:info, classes: "inline-icon"))

    assert_selector "svg.inline-icon.info-icon", count: 1
  end

  test "falls back to default color and size for unknown values" do
    component = IconComponent.new(:check, color: :unknown_color, size: :unknown_size)

    assert_equal :default, component.color
    assert_equal :md, component.size

    render_inline(component)

    assert_selector "svg.size-6", count: 1
    assert_match(/text-slate-900/, page.native.to_html)
  end

  test "allows opting out of default color classes" do
    render_inline(IconComponent.new(:check, color: nil, class: "text-purple-500 fill-purple-500"))

    assert_selector "svg.text-purple-500.fill-purple-500.check-icon", count: 1
    assert_no_match(/text-slate-900/, page.native.to_html)
    assert_no_match(/fill-slate-900/, page.native.to_html)
  end

  test "raises an error when icon name is nil or blank" do
    assert_raises(ArgumentError) { IconComponent.new(nil) }
    assert_raises(ArgumentError) { IconComponent.new("") }
    assert_raises(ArgumentError) { IconComponent.new("   ") }
  end

  test "icon helper renders app component in a view context" do
    html = vc_test_controller.view_context.icon(:check, size: :sm, color: :primary)
    fragment = Nokogiri::HTML::DocumentFragment.parse(html)

    assert_equal 1, fragment.css("svg.check-icon.size-4").count
    assert_includes fragment.to_html, "text-primary-600"
  end

  test "icon helper resolves to the app component in a component context" do
    render_inline(HelperProbeComponent.new)

    assert_selector "svg", count: 2
    assert_selector "svg.check-icon", count: 1
    assert_selector "svg.x-icon", count: 1
  end

  test "falls back to question-mark icon when primary icon rendering fails" do
    component = IconComponent.new(:missing_icon)
    icon_calls = []

    component.define_singleton_method(:native_rails_icon) do |name, **|
      icon_calls << name
      raise StandardError, "missing icon" if name == "missing-icon"

      '<svg class="fallback-icon" data=""></svg>'
    end

    render_inline(component)

    assert_equal %w[missing-icon question-mark-circle], icon_calls
    assert_selector "svg.fallback-icon", count: 1
    assert_no_match(/data=/, page.native.to_html)
  end

  test "returns nil when icon and fallback icons all fail outside local env" do
    component = IconComponent.new(:missing_icon)

    component.define_singleton_method(:native_rails_icon) do |_name, **|
      raise StandardError, "missing icon"
    end

    with_rails_env("staging") do
      assert_nothing_raised do
        render_inline(component)
      end
    end

    assert_no_selector "svg"
    assert_equal "", rendered_content.strip
  end

  test "renders development error indicator when all icon rendering fails in local env" do
    component = IconComponent.new(:check_unknown)

    component.define_singleton_method(:native_rails_icon) do |_name, **|
      raise StandardError, "missing icon"
    end

    with_rails_env("development") do
      assert_nothing_raised do
        render_inline(component)
      end
    end

    assert_text "Icon 'check-unknown' not found"
    assert_text "Suggestions: check, check-circle, check-badge"
    assert_selector "span.text-red-500", count: 1
  end

  test "does not append icon name class in production" do
    component = nil

    with_rails_env("production") do
      component = IconComponent.new(:check)
      render_inline(component)
    end

    assert_selector "svg.size-6", count: 1
    assert_no_selector "svg.check-icon"
  end

  test "render cache is enabled only when class reloading is disabled" do
    Rails.application.config.stubs(:enable_reloading).returns(false)
    assert IconComponent.render_cache_enabled?

    Rails.application.config.stubs(:enable_reloading).returns(true)
    assert_not IconComponent.render_cache_enabled?
  end

  test "render cache is bypassed when disabled" do
    with_render_cache(enabled: false) do
      first = render_icon_html(:check)
      second = render_icon_html(:check)

      assert_equal first, second
      assert IconComponent::RENDER_CACHE.empty?
    end
  end

  test "render cache serves repeated renders without re-rendering the icon" do
    with_render_cache do
      first = render_icon_html(:check, size: :sm, color: :primary)

      assert_equal 1, IconComponent::RENDER_CACHE.size

      IconComponent.any_instance.expects(:native_rails_icon).never
      second = render_icon_html(:check, size: :sm, color: :primary)

      assert_equal first, second
      assert_equal 1, IconComponent::RENDER_CACHE.size
      fragment = Nokogiri::HTML::DocumentFragment.parse(second)
      assert_equal 1, fragment.css("svg.check-icon.size-4.text-primary-600").count
    end
  end

  test "render cache keeps distinct entries for distinct icon arguments" do
    with_render_cache do
      variants = {
        check: [ :check, {} ],
        x: [ :x, {} ],
        check_sm: [ :check, { size: :sm } ],
        check_success: [ :check, { color: :success } ],
        check_fill: [ :check, { variant: :fill } ],
        check_class: [ :check, { class: "custom-class" } ],
        check_aria: [ :check, { "aria-label": "Done" } ],
        check_data: [ :check, { data: { testid: "check-icon" } } ]
      }

      # Render twice to ensure cached entries are not cross-contaminated.
      2.times do
        rendered = variants.transform_values { |(name, options)| render_icon_html(name, **options) }

        assert_equal variants.size, rendered.values.uniq.size
        assert_equal variants.size, IconComponent::RENDER_CACHE.size

        frag = rendered.transform_values { |html| Nokogiri::HTML::DocumentFragment.parse(html).at_css("svg") }

        assert_includes frag[:check]["class"], "check-icon"
        assert_includes frag[:x]["class"], "x-icon"
        assert_not_includes frag[:x]["class"], "check-icon"
        assert_includes frag[:check]["class"], "size-6"
        assert_includes frag[:check_sm]["class"], "size-4"
        assert_not_includes frag[:check_sm]["class"], "size-6"
        assert_includes frag[:check]["class"], "text-slate-900"
        assert_includes frag[:check_success]["class"], "text-green-600"
        assert_not_includes frag[:check_success]["class"], "text-slate-900"
        assert_not_equal frag[:check].inner_html, frag[:check_fill].inner_html
        assert_includes frag[:check_class]["class"], "custom-class"
        assert_not_includes frag[:check]["class"], "custom-class"
        assert_equal "Done", frag[:check_aria]["aria-label"]
        assert_nil frag[:check]["aria-label"]
        assert_equal "check-icon", frag[:check_data]["data-testid"]
        assert_nil frag[:check]["data-testid"]
      end
    end
  end

  test "render cache returns copies that callers cannot mutate" do
    with_render_cache do
      first = render_icon_html(:check)
      cached = IconComponent::RENDER_CACHE.values.first

      assert_predicate cached, :frozen?
      assert_not_same cached, first
      first << "<!-- mutated -->"

      assert_not_includes render_icon_html(:check), "mutated"
      assert_not_includes IconComponent::RENDER_CACHE.values.first, "mutated"
    end
  end

  test "render cache key is not affected by later option mutation" do
    with_render_cache do
      component = IconComponent.new(:check, class: "original")
      render_inline(component)
      original = rendered_content

      component.rails_icons_options[:class] = "mutated"

      key = IconComponent::RENDER_CACHE.keys.first
      assert_includes key.last[:class], "original"
      assert_equal original, render_icon_html(:check, class: "original")
    end
  end

  test "render cache does not store failed renders" do
    with_render_cache do
      component = IconComponent.new(:missing_icon)
      component.define_singleton_method(:native_rails_icon) do |name, **|
        raise StandardError, "missing icon" if name == "missing-icon"

        '<svg class="fallback-icon"></svg>'
      end

      render_inline(component)

      assert_selector "svg.fallback-icon", count: 1
      assert IconComponent::RENDER_CACHE.empty?
    end
  end

  test "render cache is cleared when it reaches its size limit" do
    with_render_cache do
      IconComponent::RENDER_CACHE_LIMIT.times { |i| IconComponent::RENDER_CACHE[[ "filler-#{i}", {} ]] = "x" }

      html = render_icon_html(:check)

      assert_equal 1, IconComponent::RENDER_CACHE.size
      assert_equal html, IconComponent::RENDER_CACHE.values.first
      assert_includes html, "check-icon"
    end
  end

  test "render cache does not evict while under its size limit" do
    with_render_cache do
      (IconComponent::RENDER_CACHE_LIMIT - 1).times { |i| IconComponent::RENDER_CACHE[[ "filler-#{i}", {} ]] = "x" }

      render_icon_html(:check)

      assert_equal IconComponent::RENDER_CACHE_LIMIT, IconComponent::RENDER_CACHE.size
    end
  end

  test "render cache produces correct markup under concurrent renders" do
    expected = with_render_cache(enabled: false) do
      { check: render_icon_html(:check), x: render_icon_html(:x) }
    end

    with_render_cache do
      # View contexts aren't thread-safe, so give each thread its own controller and request.
      view_contexts = Array.new(8) { build_isolated_view_context }

      results = view_contexts.each_with_index.map do |view_context, index|
        name = index.even? ? :check : :x
        Thread.new { [ name, Array.new(5) { view_context.render(IconComponent.new(name)).to_s } ] }
      end.map(&:value)

      results.each do |name, htmls|
        htmls.each { |html| assert_equal expected[name], html }
      end
      assert_equal 2, IconComponent::RENDER_CACHE.size
    end
  end

  private

  def with_render_cache(enabled: true)
    IconComponent::RENDER_CACHE.clear
    IconComponent.stubs(:render_cache_enabled?).returns(enabled)
    yield
  ensure
    IconComponent.unstub(:render_cache_enabled?)
    IconComponent::RENDER_CACHE.clear
  end

  def render_icon_html(name, **)
    render_inline(IconComponent.new(name, **))
    rendered_content
  end

  def build_isolated_view_context
    request = ActionDispatch::TestRequest.create
    request.session = ActionController::TestSession.new
    controller = vc_test_controller_class.new
    controller.request = request
    controller.view_context
  end

  def with_rails_env(name)
    original_env = Rails.env
    Rails.singleton_class.send(:define_method, :env) { ActiveSupport::EnvironmentInquirer.new(name) }
    yield
  ensure
    Rails.singleton_class.send(:define_method, :env) { original_env }
  end
end
