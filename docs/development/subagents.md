# Repository subagents

This repository includes specialized subagents in [`.github/agents/`](../../.github/agents/). They provide focused guidance for common development tasks and should be selected based on the work being requested.

| Subagent                       | Purpose                                                                                                         |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------- |
| `irida-next-feature-planner`   | Plans large features and decomposes them into actionable GitHub issues.                                         |
| `irida-next-implementer`       | Implements focused Rails, Hotwire, ViewComponent, and Nextflow changes.                                         |
| `irida-next-issue-writer`      | Drafts concise, evidence-based GitHub issues.                                                                   |
| `irida-next-researcher`        | Investigates the Rails codebase and reports current behavior and implementation patterns without editing files. |
| `irida-next-reviewer`          | Reviews changes for correctness, regressions, security, and test coverage without editing files.                |
| `irida-next-security-reviewer` | Reviews changes exclusively for concrete, exploitable security vulnerabilities.                                 |

## Choosing a subagent

- Use the **feature planner** when a request spans multiple vertical slices or needs issue decomposition.
- Use the **implementer** for a focused code change with a clear scope.
- Use the **researcher** when the current behavior or implementation pattern needs to be established before making a change.
- Use the **reviewer** after implementation when a broad correctness review is needed.
- Use the **security reviewer** for an explicit security review or vulnerability investigation.
- Use the **issue writer** to turn approved findings or plans into actionable GitHub issues.

The full instructions, search boundaries, and validation expectations for each subagent are defined in its corresponding file under [`.github/agents/`](../../.github/agents/).
