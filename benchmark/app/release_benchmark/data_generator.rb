# frozen_string_literal: true

require "base64"
require_relative "data_plan"

module ReleaseBenchmark
  # Writes a DataPlan into the database with bulk inserts (no services or callbacks, so it's fast and
  # works on older releases). Columns that don't exist in the target schema are dropped, and Logidze
  # triggers stay on so `log_data` is as wide as in production.
  class DataGenerator
    BATCH_SIZE = 2_000
    DAY = 86_400
    BASE_TIME = Time.utc(2023, 1, 1)
    # PUIDs encode time at 1/12228 s; each table gets its own monotonically increasing tick so they're unique.
    PUID_BASE_TIME = Time.utc(2025, 6, 1)
    PUID_TICK = Rational(1, 12_228)

    COUNTRIES = %w[Canada USA Mexico France Germany Brazil India Kenya Japan Australia].freeze
    PROVINCES = %w[AB BC MB NB NL NS NT NU ON PE QC SK YT].freeze
    SOURCES = %w[stool blood urine sputum wound food water soil environmental swab].freeze
    ORGANISMS = [ "Salmonella enterica", "Escherichia coli", "Listeria monocytogenes", "Campylobacter jejuni",
                  "Shigella sonnei", "Staphylococcus aureus", "Klebsiella pneumoniae", "Vibrio cholerae" ].freeze
    SEROTYPES = %w[Enteritidis Typhimurium Heidelberg Infantis Newport O157:H7 O26 O103 1/2a 4b].freeze
    CATEGORIES = %w[low medium high pending positive negative unknown resistant susceptible intermediate].freeze
    WORDS = %w[isolate sequenced received outbreak cluster sample retest verified culture pure mixed contaminated
               archived shipped reviewed flagged linked travel history reported].freeze

    def self.value_for(type, rng)
      case type
      when :date then (BASE_TIME - (rng.rand(2_000) * DAY)).strftime("%Y-%m-%d")
      when :int then rng.rand(0..120).to_s
      when :float then format("%.2f", rng.rand * 1000)
      when :text then Array.new(rng.rand(2..8)) { WORDS.sample(random: rng) }.join(" ")
      when :id then "LAB-#{rng.rand(10**7).to_s.rjust(7, '0')}"
      when :country then COUNTRIES.sample(random: rng)
      when :province then PROVINCES.sample(random: rng)
      when :source then SOURCES.sample(random: rng)
      when :organism then ORGANISMS.sample(random: rng)
      when :serotype then SEROTYPES.sample(random: rng)
      else CATEGORIES.sample(random: rng)
      end
    end

    attr_reader :plan

    def initialize(plan, out: $stdout)
      @plan = plan
      @profile = plan.profile
      @out = out
      @rng = Random.new(Integer(@profile.fetch("seed")) + 1)
      @ticks = Hash.new(0)
      @columns = {}
    end

    def call
      ActiveRecord::Base.logger = nil
      @password = Devise::Encryptor.digest(User, DataPlan::PASSWORD)
      step("users") { insert_users }
      step("groups") { insert_groups }
      step("projects") { insert_projects }
      step("members") { insert_members }
      step("group links") { insert_group_links }
      step("samples, attachments and activities") { insert_samples }
      step("automation bot") { insert_automation_bot }
      step("huge namespace files and activities") { insert_namespace_files_and_activities }
      step("workflow executions") { insert_workflow_executions }
      step("metadata templates") { insert_metadata_templates }
      step("data exports") { insert_data_exports }
      step("counters and metadata summaries") { fix_counters }
    end

    private

    def step(name)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @out.print("  #{name}...")
      yield
      @out.puts(format(" %.1fs", Process.clock_gettime(Process::CLOCK_MONOTONIC) - started))
    end

    def insert_users
      @user_ids = []
      @user_namespace_ids = []
      users = []
      namespaces = []
      routes = []
      plan.users.each do |user|
        created_at = random_time
        id = uuid
        namespace_id = uuid
        @user_ids << id
        @user_namespace_ids << namespace_id
        users << timestamps(created_at).merge(
          "id" => id, "email" => user.email, "encrypted_password" => @password, "first_name" => user.first_name,
          "last_name" => user.last_name, "confirmed_at" => created_at, "locale" => "en"
        )
        namespaces << timestamps(created_at).merge(
          "id" => namespace_id, "name" => user.email, "path" => plan.user_namespace_path(user),
          "type" => Namespaces::UserNamespace.sti_name, "owner_id" => id, "puid" => puid(Namespaces::UserNamespace)
        )
        routes << route(namespace_id, plan.user_namespace_path(user), user.email, created_at)
      end
      insert(User, users)
      insert(Namespace, namespaces)
      insert(Route, routes)
    end

    def insert_groups
      @group_ids = plan.groups.map { uuid }
      namespaces = []
      routes = []
      plan.groups.each do |group|
        created_at = random_time
        id = @group_ids[group.index]
        namespaces << timestamps(created_at).merge(
          "id" => id, "name" => group.name, "path" => group.path, "type" => Group.sti_name,
          "description" => "#{group.name} (benchmark group)", "owner_id" => @user_ids[group.owner_index],
          "parent_id" => group.parent_index && @group_ids[group.parent_index], "puid" => puid(Group),
          "public" => plan.public_group?(group.index)
        )
        routes << route(id, group.full_path, group.full_name, created_at)
      end
      insert(Namespace, namespaces)
      insert(Route, routes)
    end

    def insert_projects
      @project_ids = []
      @project_namespace_ids = []
      @project_times = []
      namespaces = []
      projects = []
      routes = []
      plan.projects.each do |project|
        created_at = random_time
        id = uuid
        namespace_id = uuid
        @project_ids << id
        @project_namespace_ids << namespace_id
        @project_times << created_at
        parent_id = project.group_index ? @group_ids[project.group_index] : @user_namespace_ids[project.user_index]
        namespaces << timestamps(created_at).merge(
          "id" => namespace_id, "name" => project.name, "path" => project.path,
          "type" => Namespaces::ProjectNamespace.sti_name, "description" => "#{project.name} (benchmark project)",
          "owner_id" => @user_ids[project.creator_index], "parent_id" => parent_id,
          "puid" => puid(Namespaces::ProjectNamespace)
        )
        projects << timestamps(created_at).merge(
          "id" => id, "creator_id" => @user_ids[project.creator_index], "namespace_id" => namespace_id, "samples_count" => 0
        )
        routes << route(namespace_id, plan.project_full_path(project), plan.project_full_name(project), created_at)
      end
      insert(Namespace, namespaces)
      insert(Project, projects)
      insert(Route, routes)
    end

    def insert_members
      rows = plan.memberships.map do |membership|
        namespace_id, owner_index = namespace_for(membership.kind, membership.namespace_index)
        timestamps(random_time).merge(
          "id" => uuid, "user_id" => @user_ids[membership.user_index], "namespace_id" => namespace_id,
          "access_level" => membership.access_level, "created_by_id" => @user_ids[owner_index]
        )
      end
      insert(Member, rows)
    end

    def insert_group_links
      rows = plan.group_links.map do |link|
        namespace_id, = namespace_for(link.kind, link.namespace_index)
        type = link.kind == :group ? Group.sti_name : Namespaces::ProjectNamespace.sti_name
        timestamps(random_time).merge(
          "id" => uuid, "group_id" => @group_ids[link.group_index], "namespace_id" => namespace_id,
          "group_access_level" => link.access_level, "namespace_type" => type
        )
      end
      insert(NamespaceGroupLink, rows)
    end

    def namespace_for(kind, index)
      if kind == :group
        [ @group_ids[index], plan.groups[index].owner_index ]
      else
        [ @project_namespace_ids[index], plan.projects[index].creator_index ]
      end
    end

    # Samples are generated project by project in batches to bound memory. Only the ids and PUIDs are
    # kept, for linking workflow executions afterwards.
    def insert_samples
      @sample_refs = {}
      vocabulary = plan.metadata_vocabulary
      common = vocabulary.first(DataPlan::COMMON_FIELDS.size)
      optional = vocabulary.drop(DataPlan::COMMON_FIELDS.size)
      min_fields, max_fields = @profile.fetch("metadata_per_sample")
      deleted_ratio = @profile.fetch("deleted_sample_ratio")
      files_ratio = @profile.fetch("samples_with_files_ratio")

      plan.projects.each do |project|
        next if project.samples.zero?

        refs = @sample_refs[project.index] = []
        creator_id = @user_ids[project.creator_index]
        project_time = @project_times[project.index]
        project.samples.times.each_slice(BATCH_SIZE) do |indexes|
          samples = []
          attachments = []
          blobs = []
          storage = []
          activities = []
          indexes.each do |i|
            created_at = project_time + (i * 37) + @rng.rand(30)
            id = uuid
            sample_puid = puid(Sample)
            name = "P#{project.index}-#{(i + 1).to_s.rjust(7, '0')}"
            fields = common.select { @rng.rand < 0.9 } +
                     optional.sample([ @rng.rand(min_fields..max_fields) - common.size, 0 ].max, random: @rng)
            metadata = fields.to_h { |field, type| [ field, self.class.value_for(type, @rng) ] }
            provenance = metadata.transform_values do
              { "id" => creator_id, "source" => "user", "updated_at" => created_at.iso8601 }
            end
            deleted = @rng.rand < deleted_ratio
            files = @rng.rand < files_ratio
            attachments_updated_at = files ? created_at + 60 : nil

            samples << timestamps(created_at).merge(
              "id" => id, "name" => name, "puid" => sample_puid, "project_id" => @project_ids[project.index],
              "description" => (@rng.rand < 0.3 ? "Benchmark sample #{name}" : nil), "metadata" => metadata,
              "metadata_provenance" => provenance, "deleted_at" => (deleted ? created_at + DAY : nil),
              "attachments_updated_at" => attachments_updated_at
            )
            refs << [ id, sample_puid ] unless deleted
            activities << activity(project, created_at, sample_id: id, sample_puid:, action: "sample_create")
            add_paired_files(id, name, attachments_updated_at, attachments, blobs, storage) if files
          end
          insert(Sample, samples)
          insert(Attachment, attachments)
          insert(ActiveStorage::Blob, blobs)
          insert(ActiveStorage::Attachment, storage)
          insert(PublicActivity::Activity, activities)
        end
      end
    end

    def add_paired_files(sample_id, sample_name, created_at, attachments, blobs, storage)
      forward_id = uuid
      reverse_id = uuid
      attachment_puid = puid(Attachment)
      [ [ forward_id, reverse_id, "forward", "R1" ], [ reverse_id, forward_id, "reverse", "R2" ] ].each do |id, other, direction, read|
        blob_id = uuid
        attachments << timestamps(created_at).merge(
          "id" => id, "puid" => attachment_puid, "attachable_id" => sample_id, "attachable_type" => "Sample",
          "metadata" => { "type" => "illumina_pe", "format" => "fastq", "direction" => direction,
                          "compression" => "gzip", "associated_attachment_id" => other }
        )
        blobs << {
          "id" => blob_id, "key" => blob_key, "filename" => "#{sample_name}_#{read}.fastq.gz",
          "content_type" => "application/gzip", "metadata" => '{"identified":true,"analyzed":true}',
          "service_name" => "local", "byte_size" => @rng.rand(10_000_000..800_000_000),
          "checksum" => Base64.strict_encode64(@rng.bytes(16)), "created_at" => created_at
        }
        storage << { "id" => uuid, "name" => "file", "record_type" => "Attachment", "record_id" => id,
                     "blob_id" => blob_id, "created_at" => created_at }
      end
    end

    def activity(project, created_at, **parameters)
      activity_row("namespaces_project_namespace.samples.create", @project_namespace_ids[project.index],
                   project.creator_index, created_at, parameters)
    end

    def activity_row(key, trackable_id, owner_index, created_at, parameters)
      {
        "id" => uuid, "key" => key, "owner_type" => "User", "owner_id" => @user_ids[owner_index],
        "trackable_type" => "Namespace", "trackable_id" => trackable_id, "parameters" => parameters,
        "created_at" => created_at, "updated_at" => created_at
      }
    end

    def insert_automation_bot
      project = plan.huge_project
      owner_id = @user_ids[project.creator_index]
      namespace_id = @project_namespace_ids[project.index]
      created_at = @project_times[project.index]
      @bot_id = uuid
      insert(User, [ timestamps(created_at).merge(
        "id" => @bot_id, "email" => "bench-automation-bot@benchmark.test", "encrypted_password" => @password,
        "first_name" => "Bench", "last_name" => "Bot 001", "confirmed_at" => created_at, "locale" => "en",
        "user_type" => "project_automation_bot"
      ) ])
      insert(NamespaceBot, [ timestamps(created_at).merge("id" => uuid, "user_id" => @bot_id,
                                                          "namespace_id" => namespace_id) ])
      insert(Member, [ timestamps(created_at).merge(
        "id" => uuid, "user_id" => @bot_id, "namespace_id" => namespace_id,
        "access_level" => DataPlan::MAINTAINER, "created_by_id" => owner_id
      ) ])
    end

    # Files and activity on the huge group and project themselves, for their Files and Activity pages.
    def insert_namespace_files_and_activities
      count = [ plan.total_samples / 1000, 30 ].max
      owner_index = plan.huge_group.owner_index
      attachments = []
      blobs = []
      storage = []
      [ @group_ids[plan.huge_group.index], @project_namespace_ids[plan.huge_project.index] ].each do |namespace_id|
        count.times { |i| add_namespace_file(namespace_id, i, attachments, blobs, storage) }
      end
      insert(Attachment, attachments)
      insert(ActiveStorage::Blob, blobs)
      insert(ActiveStorage::Attachment, storage)

      activities = Array.new(count) do |i|
        index = i % @profile.fetch("huge_group_projects")
        activity_row("group.projects.create", @group_ids[plan.huge_group.index], owner_index, random_time,
                     { project_id: @project_ids[index] })
      end
      insert(PublicActivity::Activity, activities)
    end

    def add_namespace_file(namespace_id, index, attachments, blobs, storage)
      id = uuid
      blob_id = uuid
      created_at = random_time
      attachments << timestamps(created_at).merge(
        "id" => id, "puid" => puid(Attachment), "attachable_id" => namespace_id, "attachable_type" => "Namespace",
        "metadata" => { "format" => "fasta", "compression" => "none" }
      )
      blobs << {
        "id" => blob_id, "key" => blob_key, "filename" => "reference_#{index}.fasta",
        "content_type" => "text/plain", "metadata" => '{"identified":true,"analyzed":true}',
        "service_name" => "local", "byte_size" => @rng.rand(1_000..50_000_000),
        "checksum" => Base64.strict_encode64(@rng.bytes(16)), "created_at" => created_at
      }
      storage << { "id" => uuid, "name" => "file", "record_type" => "Attachment", "record_id" => id,
                   "blob_id" => blob_id, "created_at" => created_at }
    end

    def insert_workflow_executions
      states = WorkflowExecution.states
      plan.workflow_executions.each_slice(BATCH_SIZE / 4) do |batch|
        executions = []
        links = []
        batch.each do |execution|
          refs = @sample_refs.fetch(execution.project_index, [])
          selected = execution.sample_offsets.filter_map { |offset| refs[offset] }
          next if selected.empty?

          created_at = random_time
          id = uuid
          state = execution.state
          executions << timestamps(created_at).merge(
            "id" => id, "name" => "Benchmark run #{execution.index}", "state" => states.fetch(state),
            "submitter_id" => execution.submitter_index ? @user_ids[execution.submitter_index] : @bot_id,
            "namespace_id" => execution.group_index ? @group_ids[execution.group_index] : @project_namespace_ids[execution.project_index],
            "shared_with_namespace" => execution.shared,
            "metadata" => { "pipeline_id" => "phac-nml/iridanextexample", "workflow_version" => "1.0.2" },
            "workflow_params" => { "assembler" => "stub", "project_name" => "assembly" },
            "workflow_type" => "NFL", "workflow_type_version" => "DSL2", "workflow_engine" => "nextflow",
            "workflow_engine_version" => "latest", "workflow_url" => "https://github.com/phac-nml/iridanextexample",
            "workflow_engine_parameters" => { "-r" => "1.0.2" },
            "run_id" => (%w[initial prepared].include?(state) ? nil : "run-#{execution.index}"),
            "blob_run_directory" => "benchmark/#{id}", "email_notification" => false, "update_samples" => false,
            "tags" => {}, "cleaned" => state == "completed"
          )
          selected.each do |sample_id, sample_puid|
            links << timestamps(created_at).merge(
              "id" => uuid, "workflow_execution_id" => id, "sample_id" => sample_id,
              "samplesheet_params" => { "sample" => sample_puid }, "metadata" => {}
            )
          end
        end
        insert(WorkflowExecution, executions)
        insert(SamplesWorkflowExecution, links)
      end
    end

    def insert_metadata_templates
      fields = plan.metadata_vocabulary.map(&:first)
      min_templates, max_templates = @profile.fetch("metadata_templates_per_group")
      rows = plan.groups.flat_map do |group|
        count = @rng.rand(min_templates..max_templates)
        count = [ count, 3 ].max if group.index == plan.huge_group.index
        Array.new(count) do |i|
          timestamps(random_time).merge(
            "id" => uuid, "namespace_id" => @group_ids[group.index], "created_by_id" => @user_ids[group.owner_index],
            "name" => "Template #{group.index}-#{i}", "description" => "Benchmark metadata template",
            "fields" => fields.sample(@rng.rand(5..15), random: @rng)
          )
        end
      end
      insert(MetadataTemplate, rows)
    end

    def insert_data_exports
      personas = plan.users.select(&:persona).map(&:index)
      blobs = []
      storage = []
      rows = Array.new(@profile.fetch("data_exports")) do |i|
        user_index = i < personas.size * 5 ? personas[i % personas.size] : @rng.rand(plan.users.size)
        project = plan.projects.sample(random: @rng)
        refs = @sample_refs.fetch(project.index, []).first(20)
        created_at = random_time
        type = i.even? ? "sample" : "linelist"
        parameters = { "ids" => refs.map(&:first), "namespace_id" => @project_namespace_ids[project.index] }
        parameters.merge!("attachment_formats" => %w[fastq]) if type == "sample"
        parameters.merge!("metadata_fields" => %w[country organism], "linelist_format" => "csv") if type == "linelist"
        id = uuid
        blob_id = uuid
        blobs << {
          "id" => blob_id, "key" => blob_key, "filename" => "export_#{i}.zip", "content_type" => "application/zip",
          "metadata" => '{"identified":true,"analyzed":true}', "service_name" => "local",
          "byte_size" => @rng.rand(1_000_000..50_000_000), "checksum" => Base64.strict_encode64(@rng.bytes(16)),
          "created_at" => created_at
        }
        storage << { "id" => uuid, "name" => "file", "record_type" => "DataExport", "record_id" => id,
                     "blob_id" => blob_id, "created_at" => created_at }
        timestamps(created_at).merge(
          "id" => id, "name" => "Export #{i}", "export_type" => type, "status" => "ready",
          "export_parameters" => parameters, "expires_at" => Time.now.utc + (30 * DAY), "email_notification" => false,
          "user_id" => @user_ids[user_index], "manifest" => {}, "basename" => "export_#{i}"
        )
      end
      insert(DataExport, rows)
      insert(ActiveStorage::Blob, blobs)
      insert(ActiveStorage::Attachment, storage)
    end

    def fix_counters
      connection = ActiveRecord::Base.connection
      group = connection.quote(Group.sti_name)
      project = connection.quote(Namespaces::ProjectNamespace.sti_name)
      connection.execute(<<~SQL)
        UPDATE projects p SET samples_count = c.n
        FROM (SELECT project_id, count(*) AS n FROM samples WHERE deleted_at IS NULL GROUP BY project_id) c
        WHERE c.project_id = p.id
      SQL
      connection.execute(<<~SQL)
        UPDATE namespaces n SET metadata_summary = x.summary
        FROM (
          SELECT p.namespace_id, jsonb_object_agg(c.key, c.n) AS summary
          FROM (
            SELECT s.project_id, k.key, count(*) AS n
            FROM samples s CROSS JOIN LATERAL jsonb_object_keys(s.metadata) AS k(key)
            WHERE s.deleted_at IS NULL GROUP BY s.project_id, k.key
          ) c JOIN projects p ON p.id = c.project_id
          GROUP BY p.namespace_id
        ) x
        WHERE n.id = x.namespace_id
      SQL
      descendants = <<~SQL
        SELECT gr.source_id AS group_id, pn.id AS project_namespace_id, pn.metadata_summary
        FROM routes gr
        JOIN namespaces gn ON gn.id = gr.source_id AND gn.type = #{group}
        JOIN routes pr ON pr.path LIKE gr.path || '/%'
        JOIN namespaces pn ON pn.id = pr.source_id AND pn.type = #{project}
      SQL
      connection.execute(<<~SQL)
        UPDATE namespaces g SET samples_count = x.n
        FROM (
          SELECT d.group_id, sum(p.samples_count) AS n
          FROM (#{descendants}) d JOIN projects p ON p.namespace_id = d.project_namespace_id
          GROUP BY d.group_id
        ) x
        WHERE g.id = x.group_id
      SQL
      connection.execute(<<~SQL)
        UPDATE namespaces g SET metadata_summary = x.summary
        FROM (
          SELECT t.group_id, jsonb_object_agg(t.key, t.total) AS summary
          FROM (
            SELECT d.group_id, e.key, sum(e.value::bigint) AS total
            FROM (#{descendants}) d CROSS JOIN LATERAL jsonb_each_text(d.metadata_summary) AS e(key, value)
            GROUP BY d.group_id, e.key
          ) t
          GROUP BY t.group_id
        ) x
        WHERE g.id = x.group_id
      SQL
    end

    def insert(model, rows)
      return if rows.empty?

      columns = @columns[model] ||= model.column_names.to_set
      rows = rows.map { |row| row.select { |key, _| columns.include?(key) } } if rows.first.keys.any? { |key| !columns.include?(key) }
      model.unscoped { model.insert_all!(rows, record_timestamps: false) } # rubocop:disable Rails/SkipsModelValidations
    end

    def route(source_id, path, name, created_at)
      timestamps(created_at).merge("id" => uuid, "path" => path, "name" => name, "source_type" => "Namespace",
                                   "source_id" => source_id)
    end

    def timestamps(time)
      { "created_at" => time, "updated_at" => time }
    end

    def random_time
      BASE_TIME + @rng.rand(700 * DAY)
    end

    def puid(klass)
      tick = @ticks[klass.model_prefix] += 1
      Irida::PersistentUniqueId.generate(object_class: klass, time: PUID_BASE_TIME + (tick * PUID_TICK))
    end

    def uuid
      bytes = @rng.bytes(16).bytes
      bytes[6] = (bytes[6] & 0x0f) | 0x40
      bytes[8] = (bytes[8] & 0x3f) | 0x80
      hex = bytes.pack("C*").unpack1("H*")
      "#{hex[0, 8]}-#{hex[8, 4]}-#{hex[12, 4]}-#{hex[16, 4]}-#{hex[20, 12]}"
    end

    def blob_key
      @rng.bytes(18).unpack1("H*")[0, 28]
    end
  end
end
