# frozen_string_literal: true

FixtureBot.define do
  project.creator_id { FixtureBot::Key::Uuid.generate(:users, :john_doe) }
  project.samples_count { 0 }

  project :project1 do
    namespace :project1_namespace
    samples_count 3
    # Pinned later than the implicit fixture-load timestamp so the default "updated_at desc"
    # sort deterministically surfaces this project first, regardless of row count/query plan.
    updated_at "<%= 1.minute.from_now %>"
  end

  project :project2 do
    namespace :project2_namespace
    samples_count 20
  end

  project :john_doe_project2 do
    namespace :john_doe_project2_namespace
    samples_count 1
  end

  project :john_doe_project3 do
    namespace :john_doe_project3_namespace
  end

  project :john_doe_project4 do
    namespace :john_doe_project4_namespace
  end

  project :project4 do
    namespace :project4_namespace
    samples_count 2
  end

  project :project5 do
    namespace :project5_namespace
  end

  project :project10 do
    namespace :project10_namespace
  end

  project :project20 do
    namespace :project20_namespace
  end

  project :project21 do
    namespace :project21_namespace
  end

  project :project22 do
    namespace :project22_namespace
    samples_count 2
  end

  project :project23 do
    namespace :project23_namespace
  end

  project :project24 do
    namespace :project24_namespace
  end

  project :project25 do
    namespace :project25_namespace
    samples_count 2
  end

  project :project26 do
    namespace :project26_namespace
    samples_count 1
  end

  project :project32 do
    namespace :project32_namespace
  end

  project :projectA do
    creator :jeff_doe
    namespace :projectA_namespace
    samples_count 3
  end

  project :namespace_group_link_group_one_project1 do
    creator :user24
    namespace :namespace_group_link_group_one_project1_namespace
  end

  project :namespace_group_link_group_three_project1 do
    creator :user24
    namespace :namespace_group_link_group_three_project1_namespace
  end

  project :project28 do
    creator :david_doe
    namespace :project28_namespace
    samples_count 1
  end

  project :project29 do
    namespace :project29_namespace
    samples_count 1
  end

  project :project30 do
    namespace :project30_namespace
    samples_count 1
  end

  project :project31 do
    namespace :project31_namespace
    samples_count 2
  end

  project :projectAlpha do
    creator :private_ryan
    namespace :projectAlpha_namespace
    samples_count 1
  end

  project :projectBravo do
    creator :private_ryan
    namespace :projectBravo_namespace
    samples_count 1
  end

  project :projectCharlie do
    creator :private_ryan
    namespace :projectCharlie_namespace
    samples_count 1
  end

  project :projectAlpha1 do
    creator :private_ryan
    namespace :projectAlpha1_namespace
    samples_count 1
  end

  project :projectDelta do
    creator :private_joan
    namespace :projectDelta_namespace
  end

  project :projectEcho do
    creator :private_joan
    namespace :projectEcho_namespace
  end

  project :projectDeltaSubgroupA do
    creator :private_joan
    namespace :projectDeltaSubgroupA_namespace
  end

  project :projectEchoSubgroupB do
    creator :private_joan
    namespace :projectEchoSubgroupB_namespace
  end

  project :projectFoxtrotSubgroupA do
    namespace :projectFoxtrotSubgroupA_namespace
  end

  project :projectHotel do
    namespace :projectHotel_namespace
    samples_count 1
  end

  project :projectJeff do
    creator :jeff_doe
    namespace :project_jeff_namespace
    samples_count 1
  end

  project :project33 do
    creator :jane_doe
    namespace :project33_namespace
  end

  project :project34 do
    namespace :project34_namespace
    samples_count 1
  end

  project :project35 do
    namespace :project35_namespace
  end

  project :project36 do
    creator :jeff_doe
    namespace :project_jeff_namespace
    samples_count 2
  end

  project :project37 do
    namespace :project37_namespace
    samples_count 3
  end

  project :project27 do
    creator :user27
    namespace :user27_project1_namespace
  end

  project :project38 do
    namespace :project38_namespace
  end

  project :user29_project1 do
    creator :user29
    namespace :user29_project1_namespace
    samples_count 1
  end

  project :project_janitor_end_to_end do
    creator :janitor_doe
    namespace :project_janitor_namespace
    samples_count 1
  end

  project :project_janitor_DELETE do
    creator :janitor_doe
    namespace :project_janitor_namespace
    samples_count 4
  end

  project :empty_project do
    namespace :empty_project_namespace
  end

  project :projectIndia do
    creator :private_ryan
    namespace :projectIndia_namespace
    samples_count 2
  end

  project :projectIndia1 do
    creator :private_ryan
    namespace :projectIndia1_namespace
    samples_count 1
  end

  project :projectJuliett do
    creator :private_ryan
    namespace :projectJuliett_namespace
    samples_count 2
  end

  project :projectJuliett1 do
    creator :private_ryan
    namespace :projectJuliett1_namespace
    samples_count 1
  end

  project :projectMike do
    creator :private_ryan
    namespace :projectMike_namespace
    samples_count 2
  end

  project :projectMikeA do
    creator :private_ryan
    namespace :projectMikeA_namespace
    samples_count 2
  end

  project :projectMikeB do
    creator :private_ryan
    namespace :projectMikeB_namespace
    samples_count 2
  end

  project :projectMetadata do
    creator :metadata_doe
    namespace :projectMetadata_namespace
    samples_count 3
  end

  project :projectMetadata2 do
    creator :metadata_doe
    namespace :metadata_doe_projectMetadata2_namespace
    samples_count 3
  end

  project :projectGroupSampleTransfer do
    creator :mary_doe
    namespace :project_group_sample_transfer_namespace
    samples_count 3
  end

  project :projectGroupSampleTransferTarget do
    creator :mary_doe
    namespace :project_group_sample_transfer_target_namespace
  end

  project :projectGroupSampleActions do
    creator :sample_actions_doe
    namespace :project_group_sample_actions_namespace
    samples_count 1
  end

  project :projectSubGroupSampleActions do
    creator :sample_actions_doe
    namespace :project_subgroup_sample_actions_namespace
    samples_count 1
  end

  project :projectSharedGroupSampleActionsOwner do
    creator :sample_actions_doe
    namespace :project_shared_group_sample_actions_owner_namespace
    samples_count 1
  end

  project :projectSharedGroupSampleActionsMaintainer do
    creator :sample_actions_doe
    namespace :project_shared_group_sample_actions_maintainer_namespace
    samples_count 1
  end

  project :projectSharedGroupSampleActionsAnalyst do
    creator :sample_actions_doe
    namespace :project_shared_group_sample_actions_analyst_namespace
    samples_count 1
  end

  project :projectSharedGroupSampleActionsGuest do
    creator :sample_actions_doe
    namespace :project_shared_group_sample_actions_guest_namespace
    samples_count 1
  end

  project :projectUser31 do
    creator :user31
    namespace :projectUser31_namespace
    samples_count 1
  end

  project :projectChunkedSamples do
    creator :chunked_samples_doe
    namespace :project_chunked_samples_namespace
  end

  project :projectUser32 do
    creator :user32
    namespace :user32_project1_namespace
    samples_count 3
  end

  project :subgroup1Project1 do
    namespace :public_subgroup1_project1_namespace
  end

  project :snvphyl_project do
    creator :snvphyl_user
    namespace :snvphyl_project_namespace
    samples_count 2
  end
end
