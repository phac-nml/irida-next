# frozen_string_literal: true

module ReleaseBenchmark
  # A deterministic, in-memory description of the benchmark data set (who exists, how namespaces nest,
  # how many samples each project has, ...). It is plain Ruby so it can be unit tested; DataGenerator
  # turns it into database rows.
  class DataPlan
    PERSONAS = {
      owner: "bench-owner@benchmark.test",
      heavy: "bench-heavy@benchmark.test",
      light: "bench-light@benchmark.test"
    }.freeze
    PASSWORD = "Benchmark-password-1"
    HUGE_GROUP_PATH = "bench-huge"
    HUGE_PROJECT_PATH = "bench-huge-project"

    GUEST = 10
    UPLOADER = 20
    ANALYST = 30
    MAINTAINER = 40
    OWNER = 50

    ADJECTIVES = %w[northern southern eastern western central coastal rural urban national regional provincial
                    clinical environmental veterinary agricultural marine arctic prairie mountain river].freeze
    NOUNS = %w[surveillance outbreak reference genomics sequencing typing research diagnostics response
               monitoring network laboratory consortium initiative study program cohort archive pipeline].freeze
    FIRST_NAMES = %w[Alex Sam Jordan Taylor Morgan Casey Riley Jamie Avery Quinn Drew Rowan Kai Emery Sage].freeze
    LAST_NAMES = %w[Tremblay Gagnon Roy Cote Bouchard Gauthier Morin Lavoie Fortin Smith Brown Wilson Martin
                    Lee Singh Chen Patel Nguyen].freeze

    User = Struct.new(:index, :email, :first_name, :last_name, :persona, keyword_init: true)
    Group = Struct.new(:index, :parent_index, :depth, :path, :full_path, :name, :full_name, :owner_index,
                       keyword_init: true)
    Project = Struct.new(:index, :group_index, :user_index, :path, :name, :creator_index, :samples,
                         keyword_init: true)
    Membership = Struct.new(:user_index, :kind, :namespace_index, :access_level, keyword_init: true)
    GroupLink = Struct.new(:group_index, :kind, :namespace_index, :access_level, keyword_init: true)
    # project_index is where the samples come from; group_index is set for group-level executions and
    # a nil submitter_index means the huge project's automation bot.
    WorkflowExecution = Struct.new(:index, :project_index, :group_index, :submitter_index, :shared, :state,
                                   :sample_offsets, keyword_init: true)

    COMMON_FIELDS = [
      [ "collection_date", :date ], [ "country", :country ], [ "province", :province ],
      [ "isolation_source", :source ], [ "organism", :organism ], [ "serotype", :serotype ],
      [ "patient_age", :int ], [ "lab_id", :id ]
    ].freeze
    FIELD_TYPES = %i[date int float text id category].freeze

    WORKFLOW_STATES = {
      "completed" => 60, "error" => 15, "canceled" => 5, "running" => 5, "submitted" => 5, "prepared" => 3,
      "initial" => 2, "completing" => 3, "canceling" => 2
    }.freeze

    attr_reader :profile, :users, :groups, :projects, :memberships, :group_links, :workflow_executions

    def initialize(profile)
      @profile = profile
      @rng = Random.new(Integer(profile.fetch("seed")))
      build
    end

    def persona(name)
      users.find { |user| user.persona == name }
    end

    def huge_group
      groups.first
    end

    def huge_project
      projects.first
    end

    def total_samples
      projects.sum(&:samples)
    end

    # Groups in the subtree rooted at group_index (inclusive).
    def subtree(group_index)
      @children ||= groups.group_by(&:parent_index)
      stack = [ group_index ]
      result = []
      until stack.empty?
        current = stack.pop
        result << current
        stack.concat(Array(@children[current]).map(&:index))
      end
      result
    end

    # Every tenth top-level tree after the huge group (top-level groups come first) is public.
    def public_group?(group_index)
      top_level_index(group_index) % 10 == 1
    end

    def top_level_index(group_index)
      group = groups[group_index]
      group = groups[group.parent_index] while group.parent_index
      group.index
    end

    def project_full_path(project)
      parent = project.group_index ? groups[project.group_index].full_path : user_namespace_path(users[project.user_index])
      "#{parent}/#{project.path}"
    end

    def project_full_name(project)
      parent = project.group_index ? groups[project.group_index].full_name : users[project.user_index].email
      "#{parent} / #{project.name}"
    end

    def user_namespace_path(user)
      user.email.sub("@", "_at_")
    end

    # [[field, value_type], ...]; the common fields come first and appear on most samples.
    def metadata_vocabulary
      @metadata_vocabulary ||= begin
        fields = COMMON_FIELDS.dup
        (profile.fetch("metadata_keys") - fields.size).times do |i|
          fields << [ "field_#{(i + 1).to_s.rjust(3, '0')}", FIELD_TYPES[i % FIELD_TYPES.size] ]
        end
        fields
      end
    end

    private

    def build
      build_users
      build_groups
      build_projects
      assign_samples
      build_memberships
      build_group_links
      build_workflow_executions
    end

    def build_users
      @users = PERSONAS.each_with_index.map do |(persona, email), index|
        User.new(index:, email:, first_name: "Bench", last_name: persona.to_s.capitalize, persona:)
      end
      (profile.fetch("users") - @users.size).times do
        index = @users.size
        @users << User.new(index:, email: "user#{index}@benchmark.test", first_name: FIRST_NAMES.sample(random: @rng),
                           last_name: LAST_NAMES.sample(random: @rng), persona: nil)
      end
    end

    def build_groups
      @groups = []
      owner = persona(:owner).index
      add_group(parent: nil, path: HUGE_GROUP_PATH, name: "Benchmark Huge Group", owner_index: owner)
      (profile.fetch("top_level_groups") - 1).times do
        add_group(parent: nil, path: nil, name: nil, owner_index: random_user_index)
      end

      queue = @groups.dup
      max_depth = profile.fetch("max_group_depth")
      min_children, max_children = profile.fetch("subgroups_per_group")
      until queue.empty?
        parent = queue.shift
        next if parent.depth + 1 >= max_depth

        @rng.rand(min_children..max_children).times do
          queue << add_group(parent:, path: nil, name: nil, owner_index: parent.owner_index)
        end
      end
    end

    def add_group(parent:, path:, name:, owner_index:)
      index = @groups.size
      name ||= "#{ADJECTIVES.sample(random: @rng).capitalize} #{NOUNS.sample(random: @rng)} #{index}"
      path ||= "grp-#{index}"
      group = Group.new(
        index:, parent_index: parent&.index, depth: parent ? parent.depth + 1 : 0, path:, name:, owner_index:,
        full_path: parent ? "#{parent.full_path}/#{path}" : path,
        full_name: parent ? "#{parent.full_name} / #{name}" : name
      )
      @groups << group
      group
    end

    def build_projects
      @projects = []
      owner = persona(:owner).index
      huge_tree = subtree(0)
      add_project(group_index: 0, user_index: nil, path: HUGE_PROJECT_PATH, name: "Benchmark Huge Project",
                  creator_index: owner)
      (profile.fetch("huge_group_projects") - 1).times do
        add_project(group_index: huge_tree.sample(random: @rng), user_index: nil, creator_index: owner)
      end

      heavy = persona(:heavy).index
      [ profile.fetch("projects") / 200, 3 ].max.times do
        add_project(group_index: nil, user_index: heavy, creator_index: heavy)
      end

      other_groups = (0...@groups.size).to_a - huge_tree
      (profile.fetch("projects") - @projects.size).times do
        if @rng.rand < profile.fetch("user_namespace_project_ratio")
          user_index = random_user_index
          add_project(group_index: nil, user_index:, creator_index: user_index)
        else
          group_index = other_groups.sample(random: @rng)
          add_project(group_index:, user_index: nil, creator_index: @groups[group_index].owner_index)
        end
      end
    end

    def add_project(group_index:, user_index:, creator_index:, path: nil, name: nil)
      index = @projects.size
      name ||= "#{ADJECTIVES.sample(random: @rng).capitalize} #{NOUNS.sample(random: @rng)} project #{index}"
      @projects << Project.new(index:, group_index:, user_index:, path: path || "prj-#{index}", name:,
                               creator_index:, samples: 0)
    end

    # One huge project, then a long-tailed (Zipf-like) spread over the rest, like production.
    def assign_samples
      total = profile.fetch("samples")
      huge_project.samples = (total * profile.fetch("huge_project_share")).round
      rest = @projects.drop(1)
      return if rest.empty?

      alpha = profile.fetch("sample_distribution_alpha")
      ranks = (1..rest.size).to_a.shuffle(random: @rng)
      weights = ranks.map { |rank| 1.0 / (rank**alpha) }
      remaining = total - huge_project.samples
      weight_sum = weights.sum
      rest.each_with_index { |project, i| project.samples = (remaining * weights[i] / weight_sum).floor }
      rest.max_by(&:samples).samples += remaining - rest.sum(&:samples)
    end

    def build_memberships
      @memberships = []
      seen = {}
      add = lambda do |user_index, kind, namespace_index, access_level|
        key = [ user_index, kind, namespace_index ]
        next if seen[key]

        seen[key] = true
        @memberships << Membership.new(user_index:, kind:, namespace_index:, access_level:)
      end

      @groups.each { |group| add.call(group.owner_index, :group, group.index, OWNER) if group.parent_index.nil? }
      @projects.each { |project| add.call(project.creator_index, :project, project.index, OWNER) if project.group_index }

      regular = (PERSONAS.size...@users.size).to_a
      min_members, max_members = profile.fetch("members_per_namespace")
      [ [ :group, @groups ], [ :project, @projects ] ].each do |kind, namespaces|
        namespaces.each do |namespace|
          regular.sample(@rng.rand(min_members..max_members), random: @rng).each do |user_index|
            add.call(user_index, kind, namespace.index, [ GUEST, UPLOADER, ANALYST, MAINTAINER ].sample(random: @rng))
          end
        end
      end

      heavy = persona(:heavy).index
      add.call(heavy, :group, huge_group.index, MAINTAINER)
      candidates = @groups.map { |group| [ :group, group.index ] } + @projects.map { |project| [ :project, project.index ] }
      candidates.sample(profile.fetch("heavy_memberships"), random: @rng).each do |kind, index|
        add.call(heavy, kind, index, MAINTAINER)
      end

      light = persona(:light).index
      huge_tree = subtree(0)
      small = @projects.select { |p| p.group_index && !huge_tree.include?(p.group_index) && p.samples.positive? }
      small.min_by(2, &:samples).each { |project| add.call(light, :project, project.index, ANALYST) }
    end

    def build_group_links
      @group_links = []
      seen = {}
      attempts = 0
      wanted = profile.fetch("group_links")
      while @group_links.size < wanted && attempts < wanted * 20
        attempts += 1
        group = @groups.sample(random: @rng)
        kind = @rng.rand < 0.5 ? :group : :project
        target = kind == :group ? @groups.sample(random: @rng) : @projects.sample(random: @rng)
        target_top = kind == :group ? top_level_index(target.index) : target.group_index && top_level_index(target.group_index)
        next if target_top == top_level_index(group.index)
        next if seen[[ group.index, kind, target.index ]]

        seen[[ group.index, kind, target.index ]] = true
        @group_links << GroupLink.new(group_index: group.index, kind:, namespace_index: target.index,
                                      access_level: [ GUEST, ANALYST, MAINTAINER ].sample(random: @rng))
      end
    end

    def build_workflow_executions
      @workflow_executions = []
      populated = @projects.select { |project| project.samples.positive? }
      return if populated.empty?

      cumulative = []
      running = 0
      populated.each do |project|
        running += project.samples
        cumulative << running
      end
      min_samples, max_samples = profile.fetch("samples_per_workflow_execution")
      states = WORKFLOW_STATES.flat_map { |state, weight| [ state ] * weight }

      profile.fetch("workflow_executions").times do |index|
        # Four in ten run on the huge project's samples so every execution listing scope has rows.
        variant = index % 10
        pick = @rng.rand(running)
        project = variant < 4 ? huge_project : populated[cumulative.bsearch_index { |value| value > pick }]
        count = [ @rng.rand(min_samples..max_samples), project.samples ].min
        offsets = count > project.samples / 2 ? (0...project.samples).to_a.sample(count, random: @rng) : random_offsets(project.samples, count)
        @workflow_executions << WorkflowExecution.new(
          index:, project_index: project.index, group_index: (huge_group.index if variant == 1),
          submitter_index: workflow_submitter_index(variant, project), shared: variant == 1 || variant == 3,
          state: states.sample(random: @rng), sample_offsets: offsets.sort
        )
      end
    end

    def workflow_submitter_index(variant, project)
      case variant
      when 0 then persona(:heavy).index
      when 2 then nil
      else project.creator_index
      end
    end

    def random_offsets(size, count)
      offsets = {}
      offsets[@rng.rand(size)] = true while offsets.size < count
      offsets.keys
    end

    def random_user_index
      @rng.rand(PERSONAS.size...@users.size)
    end
  end
end
