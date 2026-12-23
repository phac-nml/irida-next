# Test fixture cheat-sheet

The most-used fixtures in `test/fixtures/`, so tests can be written without opening the large YAML files. After ERB expansion there are 43 users, 83 groups, 67 projects, 90 samples and 91 workflow executions. Usage counts below are `label(:name)` occurrences under `test/`. `fixtures :all` is loaded for every test (`test/test_helper.rb`).

## How IDs and PUIDs work

- Primary keys are UUIDs derived from the label: references are written as `<%= ActiveRecord::FixtureSet.identify(:john_doe, :uuid) %>`. Polymorphic references can use label syntax (`attachable: sample1 (Sample)`, `source: group_one (Namespace)`).
- PUIDs are hard-coded per fixture as `INXT_<GRP|PRJ|USR|SAM|ATT>_<10 chars of A–Z/2–7>` (e.g. `INXT_GRP_AAAAAAAAAA`). New fixtures need a unique PUID in that format.
- Every group, project namespace and user namespace needs a matching `routes.yml` entry (`path: group-1/subgroup-1`, `source: <label> (Namespace)`).
- Users share `password1` (`DEFAULTS` in `users.yml`); emails are `<first>.<last>@localhost`.
- Every Flipper flag is enabled in tests; use `Flipper.disable(:flag)` to cover the off path.

## Users

| Fixture (uses)                      | Notable memberships (`Member::AccessLevel`)                                                                                                                                                                                                                                                                                                                 |
| ----------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `john_doe` (558)                    | OWNER of `group_one`, `group_two`, `group_three`, `group_five`, `group_twelve`, `public_group1` and many more; OWNER of `project1`, `project2`, `project22`, `project29`–`project31` namespaces. Owns `john_doe_namespace` (`john_doe_project2`). The default "can do everything" user.                                                                   |
| `ryan_doe` (123)                    | GUEST on `group_one` (expiring), `subgroup1`–`subgroup8`, `group_three`, `project1`, `project2`; MAINTAINER on `group_eight`. The usual read-only user.                                                                                                                                                                                                       |
| `jane_doe` (64)                     | No direct membership in `group_one`/`project1`. GUEST on `group_twelve`, MAINTAINER on `project29`, OWNER of `group_thirteen`.                                                                                                                                                                                                                              |
| `joan_doe` (57)                     | MAINTAINER on `group_one` (expiring), `group_two`, `group_eight`, `john_doe_project2`, `john_doe_project4`.                                                                                                                                                                                                                                                   |
| `james_doe` (48)                    | OWNER on `group_one` (expiring), `project2`, `group_five`, `project22`; ANALYST on `project1`.                                                                                                                                                                                                                                                                |
| `micha_doe` (46)                    | MAINTAINER on `group_three`, `subgroup_one_group_three`, `group_five`, `project22`.                                                                                                                                                                                                                                                                         |
| `michelle_doe` (45)                 | ANALYST on `group_one` (expiring), `project1`, `project2`, `project29`; OWNER of `group_three`; GUEST on `group_five`.                                                                                                                                                                                                                                       |
| `david_doe` (34)                    | OWNER of `david_doe_group_four`, which `group_one` is shared with (`namespace_group_link5`, GUEST).                                                                                                                                                                                                                                                           |
| `jeff_doe` (33)                     | OWNER of `group_jeff` only.                                                                                                                                                                                                                                                                                                                                 |
| `steve_doe` (21)                    | No memberships — an authenticated user with no access.                                                                                                                                                                                                                                                                                                      |
| `user_bot_account0` (27)            | `project_bot` on `project1` (UPLOADER).                                                                                                                                                                                                                                                                                                                     |
| `user_group_bot_account0` (19)      | `group_bot` on `group_one` (UPLOADER, expiring).                                                                                                                                                                                                                                                                                                            |

Membership fixtures are named `<namespace>_member_<user>`, e.g. `members(:group_one_member_john_doe)`. Automated runs are submitted by `project1_automation_bot`.

## Groups

| Fixture (uses)                                                 | Notes                                                                                     |
| -------------------------------------------------------------- | ----------------------------------------------------------------------------------------- |
| `group_one` (355)                                              | "Group 1", path `group-1`, PUID `INXT_GRP_AAAAAAAAAA`; parent of the chain `subgroup1` → `subgroup2` → … → `subgroup9`, and of `project1`, `project2` |
| `group_twelve` (43)                                            | Has `subgroup_twelve_a` (→ `subgroup_twelve_a_a`) and `subgroup_twelve_b`; projects `project29` (in `_a`), `project31` (in `_a_a`), `project30` (in `_b`) |
| `group_two`, `group_three` (+ `subgroup_one_group_three`), `group_five` | Top-level groups; `project22` is in `group_five`                                   |
| `david_doe_group_four` (23)                                    | Owned by `david_doe`                                                                      |
| `public_group1` (19)                                           | `public: true` (for the `global_groups` flag)                                             |

Common group links (namespace shared **with** group): `namespace_group_link2` shares `subgroup1` with `group_three` (ANALYST); `namespace_group_link5` shares `group_one` with `david_doe_group_four` (GUEST); `namespace_group_link3` shares `project25` with `group_five` (MAINTAINER); `namespace_group_link1` shares `project20` with `group_one` (MAINTAINER).

## Projects

`projects(:x)` has namespace `namespaces_project_namespaces(:x_namespace)`.

| Fixture (uses)              | Parent                    | PUID                  | Samples                                   |
| --------------------------- | ------------------------- | --------------------- | ----------------------------------------- |
| `project1` (282)            | `group_one`               | `INXT_PRJ_AAAAAAAAAA` | `sample1`, `sample2`, `sample30`          |
| `project2` (92)             | `group_one`               | `INXT_PRJ_AAAAAAAAAB` | 20 incl. `sample3`, `sample4`             |
| `john_doe_project2` (44)    | `john_doe_namespace`      | `INXT_PRJ_AAAAAAAAAC` | 1                                         |
| `project31` (29)            | `subgroup_twelve_a_a`     | `INXT_PRJ_AAAAAAAABD` | 2 incl. `sample34`                        |
| `project29` (19)            | `subgroup_twelve_a`       | `INXT_PRJ_AAAAAAAABB` | `sample32`                                |
| `project30` (13)            | `subgroup_twelve_b`       | `INXT_PRJ_AAAAAAAABC` | `sample33`                                |
| `project22` (11)            | `group_five`              | `INXT_PRJ_AAAAAAAAAW` | 2                                         |
| `project32` (11)            | `group_eight`             | `INXT_PRJ_AAAAAAAAA4` | 0                                         |

## Samples

| Fixture (uses)        | Project     | Metadata                                                                                  |
| --------------------- | ----------- | ----------------------------------------------------------------------------------------- |
| `sample1` (130)       | `project1`  | none; has `attachment1` (fastq, `INXT_ATT_AAAAAAAAAA`) and `attachment2`                  |
| `sample2` (61)        | `project1`  | none                                                                                      |
| `sample30` (33)       | `project1`  | `metadatafield1`/`metadatafield2` = `value1`/`value2`, provenance source `analysis`       |
| `sample32` (29)       | `project29` | same two fields, provenance source `user` (`john_doe`)                                    |
| `sample3`, `sample4`  | `project2`  | none                                                                                      |
| `sample34` (22)       | `project31` | same two fields, `analysis` provenance                                                    |
| `sample33` (14)       | `project30` | same two fields, provenance source `user` (`john_doe`)                                    |
| `sample43` (12)       | `project37` | `insdc_accession`, `country`                                                              |
| `sample28` (12)       | `project28` | keys with dots and spaces (`unique.metadata.field`, `metadata field with spaces`)        |

## Workflow executions

Unless noted, these are in `project1_namespace` and submitted by `john_doe`; `automated_example_*` and `automated_workflow_execution` are submitted by `project1_automation_bot`. `cleaned` is false unless marked.

| State        | Fixtures                                                                                                                    |
| ------------ | --------------------------------------------------------------------------------------------------------------------------- |
| `initial`    | `workflow_execution_valid` (41 uses, iridanextexample 1.0.3), `irida_next_example_new`, `workflow_execution_gasclustering` (`james_doe`, `phac-nml/gasclustering`) |
| `prepared`   | `irida_next_example_prepared`, `automated_example_prepared`                                                                 |
| `submitted`  | `irida_next_example_submitted`, `automated_example_submitted`                                                               |
| `running`    | `irida_next_example_running`, `automated_example_running`                                                                   |
| `completing` | `irida_next_example_completing_a` … `_d` (`projectA_namespace`, submitted by `jeff_doe`)                                    |
| `completed`  | `irida_next_example_completed` (cleaned), `irida_next_example_completed_unclean`, `irida_next_example_completed_with_output` (`project37_namespace`), `automated_workflow_execution` (cleaned) |
| `error`      | `irida_next_example_error` (cleaned), `irida_next_example_error_unclean`, `automated_example_error` (cleaned)                |
| `canceling`  | `irida_next_example_canceling`, `automated_example_canceling`                                                               |
| `canceled`   | `irida_next_example_canceled` (cleaned), `irida_next_example_canceled_unclean`, `automated_example_canceled` (cleaned)      |

Fixtures without a `state` use the column default (`initial`).
