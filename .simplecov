# frozen_string_literal: true

SimpleCov.load_profile "rails"
SimpleCov.cover_views "app/views/**/*.erb", "app/components/**/*.erb"
SimpleCov.group "Graphql", "app/graphql"
SimpleCov.group "View Components", "app/components"
SimpleCov.group "Policies", "app/policies"
SimpleCov.enable_coverage :branch, :method
# JobsRecord only points GoodJob at the jobs database; it has no behaviour to test
SimpleCov.skip "app/models/jobs_record.rb"
# eval coverage (enabled by cover_views) makes `delegate` & other class_eval macros report fake methods/branches
SimpleCov.coverage :branch, ignore: :eval_generated
SimpleCov.coverage :method, ignore: :eval_generated
