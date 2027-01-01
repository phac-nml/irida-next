# frozen_string_literal: true

require "csv"
require "digest"
require_relative "data_generator"

module ReleaseBenchmark
  # Builds deterministic import spreadsheets from the loaded benchmark data.
  class ImportFiles
    def initialize(context, dir: Rails.root.join("tmp/benchmarks/import_files", ReleaseBenchmark.profile_name.to_s))
      @context = context
      @dir = Pathname(dir)
      FileUtils.mkdir_p(@dir)
    end

    # Half the columns update existing metadata fields, half add new ones. Rows target existing samples
    # identified by `id_column` ("sample_puid" or "sample_name").
    def metadata(samples, rows:, columns:, format:, id_column:)
      fields = metadata_columns(columns)
      existing = samples.reorder(:id).limit(rows).pluck(id_column == "sample_puid" ? :puid : :name, :metadata)
      raise ArgumentError, "only #{existing.size} samples available for a #{rows} row import" if existing.size < rows

      # Every value must change: the import reports values equal to the current ones as errors.
      rng = Random.new(rows + columns)
      data = existing.map do |id, metadata|
        [ id, *fields.map { |name, type| changed_value(type, rng, metadata&.dig(name)) } ]
      end
      path = write("metadata-#{id_column}-#{rows}x#{columns}", format, [ id_column, *fields.map(&:first) ], data)
      [ path, fields.map(&:first) ]
    end

    # New samples; with `project_puids` the file spreads samples across projects (group-level import).
    def samples(rows:, columns:, format:, project_puids: nil)
      fields = metadata_columns(columns)
      rng = Random.new(rows * 7 + columns)
      headers = [ "sample_name", "description", *(project_puids ? [ "project_puid" ] : []), *fields.map(&:first) ]
      data = Array.new(rows) do |index|
        project = project_puids ? [ project_puids[index % project_puids.size] ] : []
        [ format("bench-import-%07d", index), "Imported by the release benchmark", *project,
          *fields.map { |_, type| DataGenerator.value_for(type, rng) } ]
      end
      name = "samples-#{project_puids ? 'group' : 'project'}-#{rows}x#{columns}"
      [ write(name, format, headers, data), fields.map(&:first) ]
    end

    def blob_for(path)
      ActiveStorage::Blob.create_and_upload!(io: File.open(path), filename: File.basename(path))
    end

    private

    def changed_value(type, rng, current)
      value = DataGenerator.value_for(type, rng)
      value = DataGenerator.value_for(type, rng) while value == current.to_s
      value
    end

    def metadata_columns(count)
      existing = @context.plan.metadata_vocabulary.first(count / 2)
      new_fields = Array.new(count - existing.size) do |i|
        [ "imported_field_#{(i + 1).to_s.rjust(2, '0')}", DataPlan::FIELD_TYPES[i % DataPlan::FIELD_TYPES.size] ]
      end
      existing + new_fields
    end

    def path_for(name, format)
      @dir.join("#{name}.#{format}").to_s
    end

    # Files are cached by content, so a different database or generator never reuses a stale file.
    def write(name, format, headers, rows)
      name = "#{name}-#{Digest::SHA256.hexdigest([ headers, rows ].to_json)[0, 12]}"
      path = path_for(name, format)
      return path if File.exist?(path)

      partial = @dir.join("#{name}.partial.#{format}").to_s

      case format
      when "csv"
        CSV.open(partial, "w") do |csv|
          csv << headers
          rows.each { |row| csv << row }
        end
      when "xlsx"
        require "caxlsx"
        package = Axlsx::Package.new
        package.workbook.add_worksheet(name: "Sheet1") do |sheet|
          sheet.add_row(headers)
          rows.each { |row| sheet.add_row(row, types: Array.new(row.size, :string)) }
        end
        package.serialize(partial)
      else
        raise ArgumentError, "unsupported import format #{format}"
      end
      File.rename(partial, path)
      path
    end
  end
end
