# frozen_string_literal: true

# GraphQL documents shared by the query and HTTP suites.
module ReleaseBenchmark
  GRAPHQL_PROJECT_SAMPLES = <<~GRAPHQL
    query($path: ID!) {
      project(fullPath: $path) {
        samples(first: 50) { nodes { puid name metadata attachmentsUpdatedAt } }
      }
    }
  GRAPHQL
  GRAPHQL_PROJECTS = "{ projects(first: 100) { nodes { puid fullPath name } } }"
end
