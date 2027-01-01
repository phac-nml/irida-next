# frozen_string_literal: true

# Sample and metadata spreadsheet imports, run the way the import dialogs run them (the same job, in
# process). Each case runs once on its own clone of the database; sizes come from the profile's
# `imports` section.
module ReleaseBenchmark
  imports = profile&.fetch("imports", nil) || {}
  columns = imports.fetch("metadata_columns", 10)
  formats = imports.fetch("formats", [ "csv" ])
  metadata_job = -> { defined?(Samples::MetadataImportJob) }
  sample_job = -> { defined?(Samples::BatchSampleImportJob) }

  # Only projects inside the group hierarchy: shared projects are not updatable through a group import.
  def self.group_samples_scope(context)
    Sample.where(project_id: own_group_project_ids(context))
  end

  def self.own_group_project_ids(context)
    Project.joins(:namespace).where(namespaces: { parent_id: context.huge_group.self_and_descendant_ids }).ids
  end

  def self.import_args(context, files, path)
    blob = files.blob_for(path)
    [ context.user(:owner), "release-benchmark-import", blob.id ]
  end

  imports.fetch("metadata_rows", []).each do |rows|
    formats.each do |format|
      import_case("metadata.group_puid.#{format}.#{rows}", requires: metadata_job,
                  prepare: lambda { |ctx, files|
                    path, fields = files.metadata(group_samples_scope(ctx), rows:, columns:, format:,
                                                                           id_column: "sample_puid")
                    { args: import_args(ctx, files, path), fields:, rows: }
                  }) do |ctx, state|
        group = Group.find(ctx.huge_group.id)
        Samples::MetadataImportJob.perform_now(group, *state[:args], {
          sample_id_column: "sample_puid", metadata_columns: state[:fields], ignore_empty_values: false
        })
        ImportRunner.check!(group)
        state[:rows]
      end
    end

    import_case("metadata.project_name.csv.#{rows}", requires: metadata_job,
                prepare: lambda { |ctx, files|
                  path, fields = files.metadata(ctx.huge_project.samples, rows:, columns:, format: "csv",
                                                                           id_column: "sample_name")
                  { args: import_args(ctx, files, path), fields:, rows: }
                }) do |ctx, state|
      namespace = Namespaces::ProjectNamespace.find(ctx.huge_project.namespace_id)
      Samples::MetadataImportJob.perform_now(namespace, *state[:args], {
        sample_id_column: "sample_name", metadata_columns: state[:fields], ignore_empty_values: false
      })
      ImportRunner.check!(namespace)
      state[:rows]
    end
  end

  imports.fetch("sample_rows", []).each do |rows|
    formats.each do |format|
      import_case("samples.project.#{format}.#{rows}", requires: sample_job,
                  prepare: lambda { |ctx, files|
                    path, fields = files.samples(rows:, columns:, format:)
                    { args: import_args(ctx, files, path), fields:, rows:,
                      before: ImportRunner.imported_samples(ctx.huge_project.id) }
                  }) do |ctx, state|
        namespace = Namespaces::ProjectNamespace.find(ctx.huge_project.namespace_id)
        Samples::BatchSampleImportJob.perform_now(namespace, *state[:args], {
          sample_name_column: "sample_name", sample_description_column: "description",
          metadata_fields: state[:fields]
        })
        ImportRunner.check!(namespace)
        ImportRunner.check_created!(ctx.huge_project.id, state[:rows], before: state[:before])
        state[:rows]
      end
    end

    import_case("samples.group.csv.#{rows}", requires: sample_job,
                prepare: lambda { |ctx, files|
                  puids = Project.where(id: own_group_project_ids(ctx)).joins(:namespace).order(:created_at)
                                 .limit(10).pluck("namespaces.puid")
                  path, fields = files.samples(rows:, columns:, format: "csv", project_puids: puids)
                  { args: import_args(ctx, files, path), fields:, rows:,
                    before: ImportRunner.imported_samples(own_group_project_ids(ctx)) }
                }) do |ctx, state|
      group = Group.find(ctx.huge_group.id)
      Samples::BatchSampleImportJob.perform_now(group, *state[:args], {
        sample_name_column: "sample_name", sample_description_column: "description",
        project_puid_column: "project_puid", metadata_fields: state[:fields]
      })
      ImportRunner.check!(group)
      ImportRunner.check_created!(own_group_project_ids(ctx), state[:rows], before: state[:before])
      state[:rows]
    end
  end
end
