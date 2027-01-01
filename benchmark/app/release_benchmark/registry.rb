# frozen_string_literal: true

module ReleaseBenchmark
  # A benchmark case. `requires` is evaluated before running; if it returns false or raises NameError/
  # NoMethodError the case is recorded as skipped (e.g. the API doesn't exist in that release).
  Case = Struct.new(:suite, :name, :options, :block, keyword_init: true) do
    def key
      "#{suite}/#{name}"
    end

    def available?(context)
      requirement = options[:requires]
      return [ true, nil ] if requirement.nil?

      result = requirement.arity.zero? ? requirement.call : requirement.call(context)
      [ result ? true : false, result ? nil : "requirement not met" ]
    rescue NameError, NoMethodError, ActiveRecord::RecordNotFound => e
      [ false, "requirement not met: #{e.message.lines.first.strip}" ]
    end
  end

  SUITE_DIRECTORIES = {
    "queries" => "queries", "http" => "http", "browser" => "browser", "imports" => "imports"
  }.freeze

  class << self
    def cases
      @cases ||= []
    end

    # A database-focused case. The block receives the Context and returns an ActiveRecord::Relation,
    # a Hash of label => Relation (all are loaded each iteration), or a Proc for non-relation work.
    def query(name, **options, &block)
      register("queries", name, options, block)
    end

    # Query cases for a sorted, paginated listing: the first and last page for every sort. The block
    # receives the Context and a "column direction" string and returns the sorted, unlimited relation.
    def paginated_query(name, sorts:, limit: 20, **options, &listing)
      sorts.each do |sort|
        key = "#{name}.sort_#{sort.tr(' .', '_')}"
        query("#{key}.page_first", **options) { |ctx| ctx.paginated(listing.call(ctx, sort), limit:) }
        query("#{key}.page_last", **options) do |ctx|
          relation = listing.call(ctx, sort)
          page = ctx.memo([ :last_page, name ]) { ctx.last_page(relation, limit:) }
          ctx.paginated(relation, page:, limit:)
        end
      end
    end

    # An end-to-end case driven over HTTP. The block receives the Context and an HttpSession; every
    # request made with `session.step` is timed.
    def http_flow(name, **options, &block)
      register("http", name, options, block)
    end

    # A Playwright case; the block receives the Context and a BrowserSession.
    def browser_flow(name, **options, &block)
      register("browser", name, options, block)
    end

    # An import case; the block receives the Context and an ImportSession and runs once per database clone.
    def import_case(name, **options, &block)
      register("imports", name, options, block)
    end

    def escape_path(path)
      path.split("/").map { |part| ERB::Util.url_encode(part) }.join("/")
    end

    def load_suites(root, suites)
      suites.each do |suite|
        Dir.glob(File.join(root, "suites", SUITE_DIRECTORIES.fetch(suite), "*.rb")).sort.each { |file| load file }
      end
    end

    private

    def register(suite, name, options, block)
      raise ArgumentError, "Duplicate benchmark case #{suite}/#{name}" if cases.any? { |c| c.suite == suite && c.name == name }

      cases << Case.new(suite:, name: name.to_s, options:, block:)
    end
  end
end
