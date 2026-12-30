# frozen_string_literal: true

require_relative "../config/environment"

# Compares samplesheet attachment lookup before and after preloading file blobs.
# Read-only: uses existing sample attachments and performs no writes.
#
# Run with `bin/rails runner benchmark/samplesheet_attachment_lookup_benchmark.rb`.
# Set ITERATIONS to change the number of measured runs (default 3).
class SamplesheetAttachmentLookupBenchmark
  BATCH_SIZES = [ 100, 500, 1000 ].freeze
  ITERATIONS = Integer(ENV.fetch("ITERATIONS", 3))

  def run
    raise ArgumentError, "ITERATIONS must be positive" unless ITERATIONS.positive?

    max_batch_size = BATCH_SIZES.max
    gids = sample_attachment_gids(max_batch_size)
    if gids.empty?
      abort "No sample attachments with files found. Run this benchmark against a development database with sample attachments."
    end

    puts "Available sample attachments: #{gids.size}"
    puts format(
      "%-10s %-12s %12s %12s %12s %12s",
      "batch", "cell type", "old queries", "new queries", "old median", "new median"
    )

    batch_sizes = BATCH_SIZES.select { |batch_size| gids.size >= batch_size }
    batch_sizes << gids.size unless batch_sizes.include?(gids.size)

    batch_sizes.each do |batch_size|
      [ [ "file_cell", true ], [ "fastq_cell", false ] ].each do |cell_type, reads_filename|
        batch = gids.first(batch_size)
        old_result = locate_and_read(batch, cell_type, reads_filename, preload: false)
        new_result = locate_and_read(batch, cell_type, reads_filename, preload: true)
        raise "#{cell_type}: old/new attachments differ" unless old_result[:values] == new_result[:values]
        if reads_filename && batch_size > 1 && new_result[:queries] >= old_result[:queries]
          raise "#{cell_type}: preloading did not reduce queries"
        end
        raise "#{cell_type}: fastq query count changed" if !reads_filename && old_result[:queries] != new_result[:queries]

        old_times = Array.new(ITERATIONS) { locate_and_read(batch, cell_type, reads_filename, preload: false)[:elapsed_ms] }
        new_times = Array.new(ITERATIONS) { locate_and_read(batch, cell_type, reads_filename, preload: true)[:elapsed_ms] }
        puts format(
          "%-10d %-12s %12d %12d %9.1f ms %9.1f ms",
          batch_size,
          cell_type,
          old_result[:queries],
          new_result[:queries],
          median(old_times),
          median(new_times)
        )
      end
    end
  end

  private

  def sample_attachment_gids(limit)
    Attachment.joins(:file_attachment)
              .where(attachable_type: Sample.polymorphic_name)
              .order(:id)
              .limit(limit)
              .map(&:to_global_id)
  end

  def locate_and_read(gids, cell_type, reads_filename, preload:)
    query_count = 0
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      query_count += 1 unless payload[:name] == "SCHEMA" || payload[:cached]
    end
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    values = ActiveRecord::Base.uncached do
      parsed_gids = gids.map { |gid| GlobalID.parse(gid) }
      options = { only: Attachment, ignore_missing: true }
      options[:includes] = { file_attachment: :blob } if preload && reads_filename
      attachments = GlobalID::Locator.locate_many(parsed_gids, **options).index_by(&:id)

      gids.filter_map do |gid|
        attachment = attachments[GlobalID.parse(gid).model_id]
        next unless attachment

        reads_filename ? attachment.filename.to_s : attachment.fastq?
      end
    end

    {
      values:,
      queries: query_count,
      elapsed_ms: (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000
    }
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  def median(values)
    sorted = values.sort
    (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]) / 2.0
  end
end

SamplesheetAttachmentLookupBenchmark.new.run
