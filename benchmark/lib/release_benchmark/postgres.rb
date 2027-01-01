# frozen_string_literal: true

require_relative "shell"

module ReleaseBenchmark
  # Thin wrapper around the PostgreSQL client tools, using the same connection settings as
  # config/database.yml (DB_HOST, DB_PORT, DB_USERNAME, DB_PASSWORD).
  module Postgres
    SECONDARY_SUFFIXES = %w[_jobs _cable].freeze

    module_function

    def env
      {
        "PGHOST" => ENV.fetch("DB_HOST", "localhost"),
        "PGPORT" => ENV.fetch("DB_PORT", "5432"),
        "PGUSER" => ENV.fetch("DB_USERNAME", "test"),
        "PGPASSWORD" => ENV.fetch("DB_PASSWORD", "test")
      }
    end

    def psql!(sql, database: "postgres")
      Shell.capture!("psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-At", "-d", database, "-c", sql, env:)
    end

    def exists?(database)
      psql!("SELECT 1 FROM pg_database WHERE datname = '#{database}'").strip == "1"
    end

    def all_databases(primary)
      [ primary ] + SECONDARY_SUFFIXES.map { |suffix| "#{primary}#{suffix}" }
    end

    def drop!(database)
      all_databases(database).each do |name|
        psql!(%(DROP DATABASE IF EXISTS "#{name}" WITH (FORCE)))
      end
    end

    def dump!(database, path)
      Shell.run!("pg_dump", "-Fc", "--no-owner", "-d", database, "-f", path, env:)
    end

    def restore!(database, path, jobs: 4)
      Shell.run!("pg_restore", "--no-owner", "--exit-on-error", "-j", jobs.to_s, "-d", database, path, env:)
    end

    # FILE_COPY clones large databases much faster than the default WAL_LOG strategy.
    def clone!(source, target)
      all_databases(source).zip(all_databases(target)).each do |from, to|
        psql!(%(DROP DATABASE IF EXISTS "#{to}" WITH (FORCE)))
        psql!(%(CREATE DATABASE "#{to}" TEMPLATE "#{from}" STRATEGY FILE_COPY))
      end
    end

    def vacuum_analyze!(database)
      Shell.run!("vacuumdb", "--analyze", "--jobs=4", "-d", database, env:)
    end

    def version
      psql!("SHOW server_version").strip
    end
  end
end
